#!/usr/bin/env bash
# Runs this skill's hand-written evals: for each evals/<case>.md, the generator
# answers the case's input with SKILL.md as its prompt, and the judge scores the
# answer 0/1 against the case's requirements. Uses the kit's own generate.sh and
# judge.sh, so Generator command / Judge command in .tlk/PROJECT.md apply.
#
# Usage: .claude/skills/contradictions-resolving/run-evals.sh [--skill-file <SKILL.md>] [--no-cache] [<case>…]
#   --skill-file  the prompt under test (default: this folder's SKILL.md) — point it
#                 at an edited copy to compare a change against the shipped one
#   --no-cache    regenerate and re-judge instead of reusing cached answers
#   <case>        case names (file stems under evals/); default: all
# Run from project root. Candidates land in .tlk/scratch/evals/contradictions-resolving/<stamp>/.
#
# Output: one line per case — `[1] <case>` or `[0] <case>` — then SCORE=<hits>/<cases>.
# Exit:   0 every case passed · 1 some failed · 2 usage error · 3 judge or generator broken
#
# These cases are not copied into .tlk/autoresearch/eval-set/: that set is scored
# against every agent Veles tunes, and these only make sense for this skill.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
skill_file="$SCRIPT_DIR/SKILL.md"
cache_flag=()
cases=()

while [ $# -gt 0 ]; do
  case "$1" in
    --skill-file) skill_file="${2:-}"; shift 2 ;;
    --no-cache)   cache_flag=(--no-cache); shift ;;
    -h|--help)    sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)           echo "Unknown arg: $1" >&2; exit 2 ;;
    *)            cases+=("$1"); shift ;;
  esac
done

[ -f "$skill_file" ] || { echo "run-evals: skill file not found: $skill_file" >&2; exit 2; }

# The evals live next to this script (kit checkout and installed copy alike).
EVALS="$SCRIPT_DIR/evals"
[ -d "$EVALS" ] || { echo "run-evals: no evals/ next to $0" >&2; exit 2; }

# The kit's autoresearch tools: in the kit checkout (skills/<name>/../../), or the
# project's submodule (talaka/) when this runs from .claude/skills/.
TOOLS=""
for t in "$SCRIPT_DIR/../../autoresearch/tools" "talaka/autoresearch/tools"; do
  if [ -f "$t/generate.sh" ] && [ -f "$t/judge.sh" ]; then TOOLS="$(cd "$t" && pwd)"; break; fi
done
[ -n "$TOOLS" ] || { echo "run-evals: cannot find autoresearch/tools (generate.sh, judge.sh)" >&2; exit 2; }

if [ "${#cases[@]}" -eq 0 ]; then
  for f in "$EVALS"/*.md; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = README.md ] && continue
    cases+=("$(basename "$f" .md)")
  done
fi
[ "${#cases[@]}" -gt 0 ] || { echo "run-evals: no cases in $EVALS" >&2; exit 2; }

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
OUT="$ARTEFACTS/scratch/evals/contradictions-resolving/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"

# Same section rules as ratchet.sh: requirements run from "## Requirements" to
# "## Reference output"; the input sits between the tlk:input markers.
entry_requirements() {
  awk '/^## Requirements/,/^## Reference output/' "$1" | sed '/^## Requirements/d;/^## Reference output/d'
}
entry_input() {
  awk '/^<!-- tlk:input:end -->/ {cap=0} cap {print} /^<!-- tlk:input:begin -->/ {cap=1}' "$1"
}

hits=0 total=0
for c in "${cases[@]}"; do
  entry="$EVALS/$c.md"
  [ -f "$entry" ] || { echo "run-evals: no such case: $c" >&2; exit 2; }
  req=$(entry_requirements "$entry")
  entry_input "$entry" > "$OUT/$c.input"
  [ -s "$OUT/$c.input" ] || { echo "run-evals: $c has no input block" >&2; exit 2; }

  rc=0
  bash "$TOOLS/generate.sh" --agent-file "$skill_file" --input-file "$OUT/$c.input" \
    --out "$OUT/$c.md" ${cache_flag[@]+"${cache_flag[@]}"} >/dev/null || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "run-evals: generator failed on $c (exit $rc) — check Generator command in .tlk/PROJECT.md" >&2
    exit 3
  fi

  rc=0
  v=$(bash "$TOOLS/judge.sh" --requirement "$req" --output-file "$OUT/$c.md" ${cache_flag[@]+"${cache_flag[@]}"}) || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "run-evals: judge failed on $c (exit $rc) — diagnose with: $TOOLS/judge.sh --self-test" >&2
    exit 3
  fi

  total=$((total+1))
  [ "$v" = 1 ] && hits=$((hits+1))
  echo "[$v] $c"
done

echo "SCORE=$hits/$total"
echo "OUTPUTS=$OUT"
[ "$hits" -eq "$total" ]
