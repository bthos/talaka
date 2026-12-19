#!/usr/bin/env bash
# trace.sh (#96): every acceptance criterion of spec.md against the AC-to-test
# map in tech-plan.md, and every mapped test against the test files.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/shared/project/tools/trace.sh"
F=".tlk/features/2026-12-19-login"

# A project with a five-criterion spec, a test file and a map; the map rows are
# passed in (the table header comes from the skill's template).
_proj() {
  local p; p=$(make_tmp_project)
  mkdir -p "$p/$F" "$p/tests"
  cat > "$p/$F/spec.md" <<'EOF'
# login — Spec

## Acceptance Criteria

- [ ] AC1: A wrong password shows "Wrong email or password".
- [ ] AC2: Five failures lock the account for 15 minutes.
  - including across devices
- [ ] AC3: The error banner reads well in dark mode.

## Open Questions

- [ ] AC9: not a criterion, a question
EOF
  cat > "$p/tests/login.test.ts" <<'EOF'
describe("login", () => {
  it("shows the wrong-password message", () => {});
  it("locks after five failures", () => {});
});
EOF
  printf '%s' "$p"
}
_map() {  # _map PROJ ROWS…
  local p="$1"; shift
  { printf '# Tech plan\n\nSome prose | with a pipe.\n\n## AC-to-Test Traceability\n\n'
    printf '| Acceptance Criterion | Test file | Test name/describe block | Status |\n'
    printf '|---|---|---|---|\n'
    printf '%s\n' "$@"
    printf '\n## Known gaps\n\n- none\n'; } > "$p/$F/tech-plan.md"
}
_trace() { local p="$1"; shift; ( cd "$p" && ARTEFACTS_DIR=.tlk bash "$TOOL" "$@" ) 2>&1; }

test_a_complete_map_passes() {
  local p out rc=0; p=$(_proj)
  _map "$p" \
    '| AC1 — wrong password message | `tests/login.test.ts` | `login > shows the wrong-password message` | written |' \
    '| AC2 lockout | tests/login.test.ts | login › locks after five failures | written |' \
    '| AC3 dark-mode banner | — | the banner against the dark theme | manual (UAT) |'
  out=$(_trace "$p" "$F") || rc=$?
  assert_eq 0 "$rc" "complete: $out"
  assert_contains "$out" "3 acceptance criteria" "the nested item is not a criterion, nor the Open Questions list"
  assert_contains "$out" "2 of 3 covered · 1 manual (UAT)"
  assert_contains "$(grep AC3 <<<"$out")" "manual" "manual (UAT) does not block"
}

test_each_gap_is_named_and_fails() {
  local p out rc=0; p=$(_proj)
  _map "$p" \
    '| AC1 | tests/login.test.ts | login > shows a different message | written |' \
    '| AC2 | tests/missing.test.ts | locks | written |' \
    '| AC7 stale | tests/login.test.ts | login | written |'
  out=$(_trace "$p" login) || rc=$?
  assert_eq 1 "$rc" "uncovered criteria fail"
  assert_contains "$(grep '^  AC1 ' <<<"$out")" 'no test named "login > shows a different message"' "a test name not in the file"
  assert_contains "$(grep '^  AC2 ' <<<"$out")" "no such test file: tests/missing.test.ts" "a file that is not there"
  assert_contains "$(grep '^  AC3 ' <<<"$out")" "not in the map" "a criterion with no row"
  assert_contains "$out" "name no criterion of spec.md: AC7" "a stale row is named"
  assert_contains "$out" "3 uncovered"
}

test_pending_is_uncovered() {
  local p rc=0; p=$(_proj)
  _map "$p" \
    '| AC1 | tests/login.test.ts | shows the wrong-password message | written |' \
    '| AC2 | | | pending |' \
    '| AC3 | | look at it | manual (UAT) |'
  assert_eq "AC2	UNCOVERED	pending in the map" "$(_trace "$p" login --tsv | grep '^AC2')" "tsv line"
  _trace "$p" login >/dev/null || rc=$?
  assert_eq 1 "$rc"
}

test_a_row_without_an_id_matches_by_text() {
  local p out; p=$(_proj)
  _map "$p" \
    '| A wrong password shows "Wrong email or password". | tests/login.test.ts | shows the wrong-password message | written |' \
    '| AC2 | tests/login.test.ts | locks after five failures | written |' \
    '| AC3 | | look | manual (UAT) |'
  out=$(_trace "$p" login --tsv)
  assert_contains "$(grep '^AC1' <<<"$out")" "covered" "matched by the criterion's words"
}

test_criteria_without_ids_are_numbered_with_a_warning() {
  local p out; p=$(_proj)
  printf '# s\n\n## Acceptance Criteria\n\n- [ ] Shows a message\n- [ ] Locks the account\n' > "$p/$F/spec.md"
  _map "$p" '| AC1 | tests/login.test.ts | wrong-password | written |' '| AC2 | tests/login.test.ts | five failures | written |'
  out=$(_trace "$p" login)
  assert_contains "$out" "numbered by position" "warns"
  assert_contains "$out" "2 of 2 covered"
}

test_ids_in_e2e_form_and_bold() {
  local p out; p=$(_proj)
  printf '# s\n\n## Acceptance Criteria\n\n- [ ] **AC-E11-04** — settings page loads clean\n- [ ] AC2. Locks\n' > "$p/$F/spec.md"
  _map "$p" '| AC-E11-04 | tests/login.test.ts | wrong-password | written |' '| AC2 | tests/login.test.ts | five failures | written |'
  out=$(_trace "$p" login --tsv)
  assert_eq "AC-E11-04 AC2" "$(cut -f1 <<<"$out" | tr '\n' ' ' | sed 's/ $//')" "ids read as written"
}

test_no_map_and_no_feature() {
  local p rc=0 out; p=$(_proj)
  out=$(_trace "$p" login) || rc=$?
  assert_eq 1 "$rc" "no tech-plan.md"
  assert_contains "$out" "no AC-to-test map"
  rc=0; _trace "$p" nothing-here >/dev/null || rc=$?
  assert_eq 2 "$rc" "unknown feature"
  printf '# s\n\nNo criteria.\n' > "$p/$F/spec.md"
  rc=0; _trace "$p" login >/dev/null || rc=$?
  assert_eq 2 "$rc" "a spec with no criteria"
}

test_template_placeholders_are_not_criteria() {
  local p rc=0 out; p=$(_proj)
  printf '# s\n\n## Acceptance Criteria\n\n- [ ] AC1\n- [ ] AC2\n' > "$p/$F/spec.md"
  out=$(_trace "$p" login) || rc=$?
  assert_eq 2 "$rc" "an unfilled spec has nothing to trace: $out"
}

test_crlf_files_read_the_same() {
  local p out f l; p=$(_proj)
  _map "$p" \
    '| AC1 | tests/login.test.ts | shows the wrong-password message | written |' \
    '| AC2 | tests/login.test.ts | locks after five failures | written |' \
    '| AC3 | | look | manual (UAT) |'
  for f in "$p/$F/spec.md" "$p/$F/tech-plan.md"; do
    cp "$f" "$f.lf"
    while IFS= read -r l || [ -n "$l" ]; do printf '%s\r\n' "$l"; done < "$f.lf" > "$f"
  done
  out=$(_trace "$p" login) || fail "CRLF broke it: $out"
  assert_contains "$out" "2 of 3 covered"
}

run_tests "$@"
