#!/usr/bin/env bash
# Collect open deferred decisions across all features, archived ones included
# (archiving a feature does not decide what it deferred, #132), and mark them as collected.
# Usage:
#   shared/deferred/tools/collect-deferred.sh [--dry-run] [--all]
#
# --dry-run  Print report without marking decisions as collected
# --all      Also show previously collected decisions
# shellcheck shell=bash

set -euo pipefail

# lib.sh: ARTEFACTS and the output helpers
source "$(cd "$(dirname "$0")/../../lifecycle/tools" && pwd)/lib.sh"

DRY_RUN=false
SHOW_ALL=false

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --all)     SHOW_ALL=true; shift ;;
    -h|--help)
      cat >&2 <<EOF
Usage: $0 [--dry-run] [--all]

Scans deferred.md in .tlk/features/*/ and .tlk/archive/features/*/ for open
decisions, prints a summary, then marks each as 'collected' so it won't appear in the next run.

Options:
  --dry-run  Preview without marking collected
  --all      Also show previously collected decisions
EOF
      exit 0
      ;;
    *) err "Unknown option: $1"; exit 1 ;;
  esac
done

FEATURES_DIR="$ARTEFACTS/features"
ARCHIVE_DIR="$ARTEFACTS/archive/features"

if [ ! -d "$FEATURES_DIR" ] && [ ! -d "$ARCHIVE_DIR" ]; then
  info "No features directory at $FEATURES_DIR"
  exit 0
fi

TOTAL=0
FEATURE_COUNT=0
COLLECTED_FILES=()

header "Deferred Decisions Report"
echo ""

STATUS_PATTERN='open'
$SHOW_ALL && STATUS_PATTERN='open|collected'

# Print the entry read so far when its status is one we report.
flush_entry() {
  [[ "$entry_status" =~ ^($STATUS_PATTERN)$ ]] || return 0
  printf "  ${BOLD}[%s]${RESET} %s\n%s\n\n" "$feature_name" "$entry_header" "$entry_lines"
  found=$((found + 1))
}

for deferred_file in "$FEATURES_DIR"/*/deferred.md "$ARCHIVE_DIR"/*/deferred.md; do
  [ -f "$deferred_file" ] || continue
  feature_name="${deferred_file%/deferred.md}"; feature_name="${feature_name##*/}"
  case "$deferred_file" in "$ARCHIVE_DIR"/*) feature_name+=", archived" ;; esac
  entry_header="" entry_status="" entry_lines="" found=0

  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    if [[ "$line" =~ ^##\ DD-[0-9]+: ]]; then
      flush_entry
      entry_header="$line" entry_status="" entry_lines=""
    elif [ -n "$entry_header" ]; then
      case "$line" in
        "- **Status:** "*) entry_status=${line#"- **Status:** "} ;;
        "- **Trigger:**"*|"- **Deferred by:**"*|"- **Date:**"*) entry_lines+="    $line"$'\n' ;;
      esac
    fi
  done < "$deferred_file"
  flush_entry

  if [ $found -gt 0 ]; then
    TOTAL=$((TOTAL + found))
    FEATURE_COUNT=$((FEATURE_COUNT + 1))
    COLLECTED_FILES+=("$deferred_file")
  fi
done

if [ $TOTAL -eq 0 ]; then
  info "No open deferred decisions found."
  exit 0
fi

echo "  Total: $TOTAL open decision(s) across $FEATURE_COUNT feature(s)"

if [ "$DRY_RUN" = true ]; then
  warn "(dry-run: decisions NOT marked as collected)"
else
  for f in "${COLLECTED_FILES[@]}"; do
    # Not sed: on Git Bash it drops the CRs of a CRLF file, and a bare -i takes
    # the script as its suffix on macOS.
    while IFS= read -r line || { eof=true; [ -n "$line" ]; }; do
      [ "${line%$'\r'}" != "- **Status:** open" ] || line="${line/open/collected}"
      printf '%s' "$line"
      ${eof:-false} || printf '\n'
    done < "$f" > "$f.tmp"
    unset eof
    cat "$f.tmp" > "$f"
    rm -f "$f.tmp"
  done
  success "Marked as 'collected' — will not appear in next run"
fi
