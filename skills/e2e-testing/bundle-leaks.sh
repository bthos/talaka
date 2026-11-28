#!/usr/bin/env bash
# Strings that must not be in a build: fixtures in the production bundle, or
# real endpoints and SDKs in the E2E test build.
# Usage: .claude/skills/e2e-testing/bundle-leaks.sh DIR PATTERN… | DIR -f FILE
#   PATTERN  fixed string, matched case-sensitively in every text file under DIR
#   -f FILE  one pattern per line; blank lines and lines starting with # skipped
# Output, one line per pattern found in a file, sorted:
#   leak<TAB><pattern><TAB><path relative to DIR>
# then:  LEAKS=n PATTERNS=n   (pattern/file pairs found, patterns checked)
# Exit 0: clean. Exit 1: a leak. Exit 2: usage error or DIR missing (build first).

set -euo pipefail

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

[ $# -ge 2 ] || usage
dir="${1%/}"; shift
[ -d "$dir" ] || { echo "ERROR: no $dir — build it first" >&2; exit 2; }

patterns=()
if [ "$1" = "-f" ]; then
  [ $# -eq 2 ] || usage
  [ -f "$2" ] || { echo "ERROR: no pattern file $2" >&2; exit 2; }
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    patterns+=( "$line" )
  done < "$2"
else
  patterns=( "$@" )
fi
[ "${#patterns[@]}" -gt 0 ] || { echo "ERROR: no patterns" >&2; exit 2; }

out=()
for pat in "${patterns[@]}"; do
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    f="${f//\\//}"   # some Windows greps print backslashes
    out+=( "leak	$pat	${f#"$dir"/}" )
  done < <(grep -rIlF -e "$pat" -- "$dir" 2>/dev/null || true)
done

if [ "${#out[@]}" -gt 0 ]; then
  printf '%s\n' "${out[@]}" | LC_ALL=C sort
fi
echo "LEAKS=${#out[@]} PATTERNS=${#patterns[@]}"
[ "${#out[@]}" -eq 0 ]
