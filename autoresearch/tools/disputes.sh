#!/usr/bin/env bash
# Rounds the two judges disagree about (#93): list them, read one, settle it.
#
# With `Second judge command` set, ratchet.sh accepts a prompt change only when
# both judges agree. When they do not, it keeps the baseline and writes the case
# to .tlk/autoresearch/disputes/<round>.md. Only a person settles it.
#
# Usage (from the project root; `tlk ratchet disputes …`):
#   disputes.sh [list]           open disputes, one line each
#   disputes.sh show ROUND       the case: numbers, verdicts, the change
#   disputes.sh accept ROUND     put the change in, as an accepted round would
#   disputes.sh reject ROUND     leave the baseline
#
# accept refuses when the live file has changed since the round: the verdicts
# were about another text. A settled case moves to disputes/settled/.
# Exit: 0 · 2 bad arguments, no such dispute · 3 cannot be applied.

set -euo pipefail

# shellcheck source=../../shared/lifecycle/tools/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/shared/lifecycle/tools/lib.sh"
cd "$PROJECT_ROOT"

AR="$ARTEFACTS/autoresearch"
DIR="$AR/disputes"

target_of() { sed -n 's/^- \*\*Target:\*\* `\(.*\)`$/\1/p' "$1" | head -n 1; }

cmd="${1:-list}"; round="${2:-}"
case "$cmd" in
  -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  list)
    n=0
    for f in "$DIR"/*.md; do
      [ -f "$f" ] || continue
      n=$((n + 1)); r=${f##*/}
      printf '  %s  %s\n' "${r%.md}" "$(target_of "$f")"
    done
    if [ "$n" -eq 0 ]; then echo "  No open disputes."
    else echo "  Read one: tlk ratchet disputes show <round>. Settle it: accept <round> or reject <round>."; fi
    exit 0 ;;
  show|accept|reject) ;;
  *) echo "disputes: list, show, accept or reject (see --help)" >&2; exit 2 ;;
esac

case "$round" in ''|.*|*[!A-Za-z0-9._-]*) echo "disputes: $cmd needs a round id (see: disputes.sh list)" >&2; exit 2 ;; esac
f="$DIR/$round.md"
[ -f "$f" ] || { echo "disputes: no open dispute '$round'" >&2; exit 2; }
if [ "$cmd" = show ]; then cat "$f"; exit 0; fi

if [ "$cmd" = accept ]; then
  target=$(target_of "$f")
  base="$AR/variants/$round/baseline/$target"
  prop="$AR/variants/$round/proposal/$target"
  if [ -z "$target" ] || [ ! -f "$base" ] || [ ! -f "$prop" ]; then
    echo "disputes: the snapshot of round $round is gone — apply the diff in $f by hand, then: reject $round" >&2; exit 3
  fi
  if ! cmp -s "$base" "$target"; then
    echo "disputes: $target has changed since the round, so its verdicts no longer apply." >&2
    echo "          Apply the diff by hand if you still want it, then: reject $round" >&2; exit 3
  fi
  cp "$prop" "$target"
  manifest_set_hash "$target" "$(kit_sha256_file "$target")"
  # The composites of the round, from the row ratchet.sh logged for it.
  row=$(grep -F "\"round\":\"$round\"" "$AR/runs/rejected.jsonl" 2>/dev/null | tail -n 1 || true)
  num() { local v; v=$(printf '%s' "$row" | sed -n "s/.*[{,]\"$1\":\([-0-9.]*\).*/\1/p"); printf '%s' "${v:-null}"; }
  mkdir -p "$AR/runs"
  printf '{"ts":"%s","round":"%s","file":"%s","baseline_composite":%s,"proposal_composite":%s,"rationale":"disputed, accepted by the user"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$round" "$target" "$(num baseline_composite)" "$(num proposal_composite)" >> "$AR/runs/ratchet.jsonl"
  echo "  Accepted: $target now carries the change of round $round."
else
  echo "  Rejected: the baseline stays."
fi
mkdir -p "$DIR/settled"
printf '\n**Settled %s:** %sed by the user.\n' "$(date +%Y-%m-%d)" "$cmd" >> "$f"
mv -f "$f" "$DIR/settled/$round.md"
