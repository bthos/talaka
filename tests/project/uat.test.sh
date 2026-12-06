#!/usr/bin/env bash
# shared/project/tools/uat.sh — the user's verdict at UAT, recorded as data
# (issue #92): a handoff entry the routing table reads, a uat.jsonl row with
# file hashes, and per-round copies of the spec.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

_proj() {
  local proj; proj=$(make_tmp_project)
  local d="$proj/.tlk/features/2026-11-01-export"
  mkdir -p "$d/mockups" "$proj/talaka"
  cp -R "$KIT_ROOT/shared" "$proj/talaka/"
  printf '# Spec\nCSV only\n' > "$d/spec.md"
  printf '# UX\n' > "$d/ux-design.md"
  printf '<svg/>' > "$d/mockups/main.svg"
  printf '<svg/>' > "$d/mockups/dialog.svg"
  printf '# Handoff Log\n' > "$d/handoff-log.md"
  printf '%s' "$proj"
}

_uat() {  # _uat PROJ ARGS...
  local proj="$1"; shift
  ( cd "$proj" && bash talaka/shared/project/tools/uat.sh "$@" )
}

test_reject_logs_a_return_entry_the_routing_table_reads() {
  local proj; proj=$(_proj)
  local d="$proj/.tlk/features/2026-11-01-export"
  _uat "$proj" reject 2026-11-01-export "JSON export is missing" --back ux >/dev/null
  local log; log=$(cat "$d/handoff-log.md")
  [[ "$log" =~ \#\#\ [0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}\ \[User\]\ →\ Coordinator\ \[UAT\]\ fail ]] \
    || _fail_line "no dated [User] → Coordinator [UAT] fail entry"
  assert_contains "$log" "Result: rejected — JSON export is missing" "with the reason"
  assert_contains "$log" "Recommend: /ux-designing" "--back ux routes to ux-designing"
  assert_contains "$(cat "$d/uat.jsonl")" '"round":1,"verdict":"reject","reason":"JSON export is missing","back":"ux"' "a data row"
  assert_file_exists "$d/uat/round-1/spec.md" "the spec as it was at the verdict"
}

test_second_round_names_what_changed() {
  local proj; proj=$(_proj)
  local d="$proj/.tlk/features/2026-11-01-export"
  _uat "$proj" reject .tlk/features/2026-11-01-export "needs paging" >/dev/null
  printf '<svg changed/>' > "$d/mockups/dialog.svg"
  printf '# Spec\nCSV and JSON\n' > "$d/spec.md"
  local out; out=$(_uat "$proj" accept .tlk/features/2026-11-01-export)
  assert_contains "$out" "UAT round 2: accepted → /architecture-planning" "accept routes to architecture-planning"
  assert_contains "$out" "changed since round 1: mockups/dialog.svg spec.md" "lists the changed files only"
  assert_contains "$(cat "$d/uat/round-1/spec.md")" "CSV only" "round 1's copy is kept"
  assert_contains "$(cat "$d/handoff-log.md")" "[UAT] pass" "accept is a pass"
  assert_contains "$(_uat "$proj" status 2026-11-01-export)" "round 2  accept" "status lists the rounds"
}

test_reject_needs_a_reason_and_scope_goes_to_the_spec() {
  local proj; proj=$(_proj)
  local rc=0; _uat "$proj" reject 2026-11-01-export >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "no reason, no verdict"
  _uat "$proj" reject-scope 2026-11-01-export "drop the export, do import instead" >/dev/null
  local d="$proj/.tlk/features/2026-11-01-export"
  assert_contains "$(cat "$d/handoff-log.md")" "Recommend: /requirements-eliciting" "scope change goes back to the spec"
  assert_contains "$(cat "$d/uat.jsonl")" '"verdict":"reject-scope"' "and is marked as scope"
  rc=0; _uat "$proj" accept nope >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "an unknown feature is an error"
}

test_diff_shows_what_changed_since_the_last_verdict() {
  # #105: the delta is for the review before the next verdict, not after it.
  local proj; proj=$(_proj)
  local d="$proj/.tlk/features/2026-11-01-export"
  assert_contains "$(_uat "$proj" diff 2026-11-01-export)" "no verdict recorded yet"
  _uat "$proj" reject 2026-11-01-export "JSON export is missing" >/dev/null
  assert_contains "$(_uat "$proj" diff 2026-11-01-export)" "nothing changed (4 file(s) as reviewed)"
  printf '# Spec\nCSV and JSON\n' > "$d/spec.md"
  printf '<svg id="2"/>' > "$d/mockups/main.svg"
  printf '<svg/>' > "$d/mockups/json.svg"
  rm "$d/mockups/dialog.svg"
  printf 'progress\n' >> "$d/handoff-log.md"
  local out; out=$(_uat "$proj" diff 2026-11-01-export)
  assert_contains "$out" "Since UAT round 1 (reject — JSON export is missing):"
  assert_contains "$out" "changed  mockups/main.svg"
  assert_contains "$out" "changed  spec.md"
  assert_contains "$out" "new      mockups/json.svg"
  assert_contains "$out" "removed  mockups/dialog.svg"
  assert_contains "$out" "(1 file(s) unchanged)"
  assert_not_contains "$out" "handoff-log.md" "the log is not something the user reviews"
  assert_contains "$out" "--- spec.md (round 1)"
  assert_contains "$out" "+CSV and JSON"
  assert_contains "$out" "-CSV only"
  assert_not_contains "$(_uat "$proj" diff 2026-11-01-export --names)" "+CSV and JSON" "--names: the list only"
  _uat "$proj" accept 2026-11-01-export >/dev/null
  assert_contains "$(_uat "$proj" diff 2026-11-01-export)" "Since UAT round 2 (accept):" "compares with the latest round"
}

run_tests "$@"
