#!/usr/bin/env bash
# Record the user's verdict at UAT (the mockups stop), so it is data and not
# only a turn of the conversation.
#
# Usage (from the project root):
#   shared/project/tools/uat.sh accept       <feature> ["what made it good enough"]
#   shared/project/tools/uat.sh reject       <feature> "why" [--back ux|mockups|spec]
#   shared/project/tools/uat.sh reject-scope <feature> "why"
#   shared/project/tools/uat.sh status       <feature>
#
#   accept        The mockups (and the spec and UX under them) are approved.
#   reject        They are not good enough. --back says which step redoes them:
#                 mockups (default), ux or spec. The reason is required: it is
#                 what the next step is asked to fix, and what Veles later
#                 scores the upstream skills against.
#   reject-scope  Not a quality verdict: the user changed what they want
#                 ("different feature", "drop the export"). Goes back to the
#                 spec and never into the eval set.
#   status        The rounds so far.
#
# Each verdict:
#   - appends a return entry from the user to the feature's handoff-log.md
#     (`[User] → Coordinator [UAT] pass|fail`), with Recommend: naming the next
#     step, so the routing table and the dashboard read it like any other;
#   - appends a row to <feature>/uat.jsonl: round, verdict, reason, back, and a
#     content hash of every document and mockup in the feature folder;
#   - copies spec.md and ux-design.md to <feature>/uat/round-N/, since .tlk/ is
#     not in git and a later round has nothing else to diff against;
#   - prints which files changed since the previous round.
#
# Exit codes: 0 recorded · 2 bad arguments.
# shellcheck shell=bash

set -euo pipefail
case "$0" in */*) _self_dir="${0%/*}" ;; *) _self_dir="." ;; esac
source "$_self_dir/../../lifecycle/tools/lib.sh"

usage() { sed -n '5,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

VERDICT="${1:-}"; FEATURE="${2:-}"
case "$VERDICT" in accept|reject|reject-scope|status) ;; -h|--help) usage ;; *) usage ;; esac
[ -n "$FEATURE" ] || usage
shift 2
REASON="" BACK="mockups"
while [ $# -gt 0 ]; do
  case "$1" in
    --back) BACK="${2:-}"; shift 2 ;;
    -*)     err "uat: unknown option $1"; exit 2 ;;
    *)      [ -z "$REASON" ] || { err "uat: one reason, quoted"; exit 2; }
            REASON="$1"; shift ;;
  esac
done
case "$BACK" in mockups|ux|spec) ;; *) err "uat: --back takes mockups, ux or spec"; exit 2 ;; esac

dir=""
for c in "$FEATURE" "$ARTEFACTS/features/$FEATURE"; do
  [ -d "$c" ] && { dir="${c%/}"; break; }
done
[ -n "$dir" ] || { err "uat: '$FEATURE' is not a feature folder"; exit 2; }
jsonl="$dir/uat.jsonl"

# Rounds recorded so far, and the file hashes of the last one.
round=0; last_files=""
if [ -f "$jsonl" ]; then
  round=$(grep -c '"round"' "$jsonl" || true)
  last_files=$(tail -n 1 "$jsonl")
fi

if [ "$VERDICT" = status ]; then
  if [ "$round" -eq 0 ]; then echo "UAT: no verdict recorded yet for ${dir##*/}"; exit 0; fi
  echo "UAT rounds for ${dir##*/}:"
  while IFS= read -r line; do
    r=${line#*\"round\":}; r=${r%%,*}
    v=${line#*\"verdict\":\"}; v=${v%%\"*}
    why=${line#*\"reason\":\"}; why=${why%%\",\"*}
    printf '  round %s  %-12s %s\n' "$r" "$v" "$why"
  done < "$jsonl"
  exit 0
fi

case "$VERDICT" in reject|reject-scope)
  [ -n "$REASON" ] || { err "uat: $VERDICT needs a reason — it is what the next step is asked to fix"; exit 2; } ;;
esac
round=$((round + 1))

# What the user looked at: the feature's documents and mockups, not its logs.
json_escape() {
  local s="$1"
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\t'/\\t}; s=${s//$'\r'/}; s=${s//$'\n'/\\n}
  printf '%s' "$s"
}
files_json="" changed=()
while IFS= read -r f; do
  rel=${f#"$dir"/}
  case "$rel" in
    handoff-log.md|LESSONS.md|deferred.md|outcome.md|receipt.md|estimate.json|trials.json|*.jsonl|uat/*|.*) continue ;;
  esac
  h=$(kit_sha256_file "$f") || continue
  files_json+="${files_json:+,}\"$(json_escape "$rel")\":\"$h\""
  if [ -n "$last_files" ]; then
    case "$last_files" in *"\"$(json_escape "$rel")\":\"$h\""*) ;; *) changed+=( "$rel" ) ;; esac
  fi
done < <(find "$dir" -type f 2>/dev/null | LC_ALL=C sort)

mkdir -p "$dir/uat/round-$round"
for f in spec.md ux-design.md; do
  [ -f "$dir/$f" ] && cp "$dir/$f" "$dir/uat/round-$round/$f"
done

now_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"ts":"%s","round":%d,"verdict":"%s","reason":"%s","back":%s,"files":{%s}}\n' \
  "$now_iso" "$round" "$VERDICT" "$(json_escape "$REASON")" \
  "$( [ "$VERDICT" = reject ] && printf '"%s"' "$BACK" || printf 'null')" "$files_json" >> "$jsonl"

case "$VERDICT" in
  accept)       status=pass; result="accepted"
                rec="/architecture-planning"; why="the user approved the mockups at UAT round $round" ;;
  reject)       status=fail; result="rejected"
                case "$BACK" in
                  mockups) rec="/mockups-creating" ;;
                  ux)      rec="/ux-designing" ;;
                  spec)    rec="/requirements-eliciting" ;;
                esac
                why="the user rejected UAT round $round; the reason is what to fix" ;;
  reject-scope) status=fail; result="rejected (scope)"
                rec="/requirements-eliciting"; why="the user changed what they want, not a quality verdict" ;;
esac
[ -n "$REASON" ] && result="$result — $REASON"

log="$dir/handoff-log.md"
{
  printf '\n## %s [User] → Coordinator [UAT] %s\n' "$(date '+%Y-%m-%d %H:%M')" "$status"
  printf 'Result: %s\n' "$result"
  printf 'Artifacts: %s, uat/round-%d/\n' "${jsonl#"$PROJECT_ROOT"/}" "$round"
  printf 'Recommend: %s\n' "$rec"
  printf 'Why: %s\n' "$why"
  printf 'Blockers: None\n'
} >> "$log"

echo "UAT round $round: $result → $rec"
if [ "$round" -gt 1 ]; then
  if [ ${#changed[@]} -eq 0 ]; then
    echo "  nothing changed since round $((round - 1))"
  else
    echo "  changed since round $((round - 1)): ${changed[*]}"
  fi
fi
