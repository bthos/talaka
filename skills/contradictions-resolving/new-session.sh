#!/usr/bin/env bash
# Creates a TRIZ worksheet for /contradictions-resolving.
#
# Usage: .claude/skills/contradictions-resolving/new-session.sh <slug> [<feature-path>]
#   With a feature path: writes <feature-path>/triz-<slug>.md (the side-loop case).
#   Without one:         creates .tlk/features/YYYY-MM-DD-triz-<slug>/ with
#                        triz-<slug>.md and handoff-log.md (standalone).
# Example: .claude/skills/contradictions-resolving/new-session.sh cache-freshness .tlk/features/2026-12-01-billing
# Run from project root. Never overwrites an existing worksheet.

set -euo pipefail

if [ $# -lt 1 ] || [ -z "$1" ]; then
  echo "Usage: $0 <slug> [<feature-path>]" >&2
  echo "Example: $0 cache-freshness .tlk/features/2026-12-01-billing" >&2
  exit 1
fi

SLUG="$1"
case "$SLUG" in
  *[!a-z0-9-]*|-*|"") echo "ERROR: slug must be lowercase letters, digits and dashes: $SLUG" >&2; exit 1 ;;
esac
FEATURE_PATH="${2:-}"
DATE=$(date +%Y-%m-%d)
ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"

# Locate the template directory — kit-submodule path or installed-skill path.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -d "$SCRIPT_DIR/templates" ]; then
  TPL="$SCRIPT_DIR/templates"
elif [ -d "talaka/skills/contradictions-resolving/templates" ]; then
  TPL="talaka/skills/contradictions-resolving/templates"
else
  echo "ERROR: cannot locate contradictions-resolving templates dir" >&2
  exit 2
fi

if [ -n "$FEATURE_PATH" ]; then
  FEATURE_PATH="${FEATURE_PATH%/}"
  [ -d "$FEATURE_PATH" ] || { echo "ERROR: feature folder not found: $FEATURE_PATH" >&2; exit 1; }
  DIR="$FEATURE_PATH"
  MODE=side-loop
else
  DIR="$ARTEFACTS/features/${DATE}-triz-${SLUG}"
  MODE=standalone
fi
TRIZ_ID="$(basename "$DIR")"
SHEET="$DIR/triz-${SLUG}.md"

render() {
  sed -e "s|{{SLUG}}|${SLUG}|g" \
      -e "s|{{DATE}}|${DATE}|g" \
      -e "s|{{TRIZ_ID}}|${TRIZ_ID}|g" \
      "$1" > "$2"
}

if [ -f "$SHEET" ]; then
  echo "Worksheet already exists: $SHEET"
else
  mkdir -p "$DIR"
  render "$TPL/triz.md" "$SHEET"
  echo "Created: $SHEET"
fi

if [ "$MODE" = standalone ] && [ ! -f "$DIR/handoff-log.md" ]; then
  render "$TPL/handoff-log.md" "$DIR/handoff-log.md"
  echo "Created: $DIR/handoff-log.md"
fi

echo ""
echo "MODE=$MODE"
echo "FEATURE_PATH=$DIR"
echo "WORKSHEET=$SHEET"
