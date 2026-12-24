#!/usr/bin/env bash
# shared/deferred/tools/collect-deferred.sh — report open decisions, then mark
# them collected.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

COLLECT="$KIT_ROOT/shared/deferred/tools/collect-deferred.sh"

# _feature PROJ NAME — two decisions: DD-001 open, DD-002 already collected.
_feature() {
  mkdir -p "$1/.tlk/features/$2"
  cat > "$1/.tlk/features/$2/deferred.md" <<'MD'
# Deferred Decisions

## DD-001: cache the index
- **Deferred by:** cmok
- **Date:** 2026-01-02
- **Trigger:** when the list passes 1000 rows
- **Status:** open
- **Context:** not worth it yet

## DD-002: drop the shim
- **Deferred by:** bagnik
- **Date:** 2026-01-03
- **Trigger:** next major
- **Status:** collected
- **Context:** still used
MD
}
_collect() { ( cd "$1" && shift && ARTEFACTS_DIR="$PWD/.tlk" bash "$COLLECT" "$@" 2>&1 ); }

test_open_decisions_are_reported_then_marked() {
  local proj out f; proj=$(make_tmp_project)
  _feature "$proj" one; _feature "$proj" two
  f="$proj/.tlk/features/one/deferred.md"
  out=$(_collect "$proj") || fail "collect failed: $out"
  assert_contains "$out" "## DD-001: cache the index"
  assert_contains "$out" "when the list passes 1000 rows"
  assert_not_contains "$out" "DD-002" "a collected one is not reported again"
  assert_contains "$out" "Total: 2 open decision(s) across 2 feature(s)"
  assert_file_not_contains "$f" "**Status:** open"
  assert_eq 2 "$(grep -c '^- \*\*Status:\*\* collected$' "$f")" "DD-001 is marked"
  assert_eq "deferred.md" "$(ls -A "${f%/*}")" "no backup file left behind"
  assert_contains "$(_collect "$proj")" "No open deferred decisions found"
}

test_dry_run_marks_nothing() {
  local proj out; proj=$(make_tmp_project); _feature "$proj" one
  out=$(_collect "$proj" --dry-run)
  assert_contains "$out" "DD-001"
  assert_file_contains "$proj/.tlk/features/one/deferred.md" "**Status:** open"
}

test_all_shows_collected_ones_too() {
  local proj out; proj=$(make_tmp_project); _feature "$proj" one
  out=$(_collect "$proj" --dry-run --all)
  assert_contains "$out" "DD-001"
  assert_contains "$out" "DD-002: drop the shim" "the last entry of a file counts"
}

test_archived_features_are_collected_too() {
  # Issue #132: once archived, a feature's open decisions were never seen again.
  local proj out f; proj=$(make_tmp_project); _feature "$proj" done-one
  mkdir -p "$proj/.tlk/archive"; mv "$proj/.tlk/features" "$proj/.tlk/archive/features"
  out=$(_collect "$proj") || fail "collect failed: $out"
  assert_contains "$out" "[done-one, archived]"
  assert_contains "$out" "Total: 1 open decision(s) across 1 feature(s)"
  f="$proj/.tlk/archive/features/done-one/deferred.md"
  assert_file_not_contains "$f" "**Status:** open"
}

test_crlf_files_are_collected_and_stay_crlf() {
  local proj out f; proj=$(make_tmp_project); _feature "$proj" one
  f="$proj/.tlk/features/one/deferred.md"
  awk '{ printf "%s\r\n", $0 }' "$f" > "$f.new"; mv "$f.new" "$f"
  local lines; lines=$(tr -cd '\r' < "$f" | wc -c)
  out=$(_collect "$proj")
  assert_contains "$out" "Total: 1 open decision(s)"
  assert_eq "$lines" "$(tr -cd '\r' < "$f" | wc -c)" "line endings kept"
  assert_contains "$(_collect "$proj")" "No open deferred decisions found"
}

run_tests "$@"
