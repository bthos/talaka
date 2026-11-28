#!/usr/bin/env bash
# PROJECT.md field values as the project tools read them (md_field in
# bump-version.sh, validate-config.sh, check-coverage.sh): verbatim apart from
# backticks, the label's closing ** and CR (issues #59, #68, #69, #71).
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

VALIDATE="$KIT_ROOT/shared/project/tools/validate-config.sh"
BUMP="$KIT_ROOT/shared/project/tools/bump-version.sh"

# _project_md DIR LINE_ENDING — a filled PROJECT.md (LF or CRLF).
_project_md() {
  mkdir -p "$1/.tlk"
  printf -- '- **Test command:** `node --test tests/*.test.js`%s
- **Build command:** `npm run build`%s
- **Version files:** `package.json`%s
- **Key conventions:** `don'"'"'t mock chrome.* APIs; keep "quotes"`%s
' "$2" "$2" "$2" "$2" > "$1/.tlk/PROJECT.md"
  printf '{\n  "name": "x",\n  "version": "0.2.2"\n}\n' > "$1/package.json"
}

test_validate_prints_values_verbatim() {
  local proj out; proj=$(make_tmp_project); _project_md "$proj" ''
  out=$( cd "$proj" && bash "$VALIDATE" 2>&1 ) || fail "validate failed: $out"
  assert_contains "$out" "→ node --test tests/*.test.js" "a glob survives"
  assert_contains "$out" "→ don't mock chrome.* APIs; keep \"quotes\"" "quotes and * survive"
}

test_validate_execs_no_xargs() {
  # xargs re-execs with the whole environment: "environment is too large for
  # exec" in a big Git Bash session (#68), and it parses quotes (#59).
  assert_not_contains "$(grep -v '^[[:space:]]*#' "$VALIDATE")" "xargs"
}

test_bump_reads_a_crlf_project_md() {
  local proj out; proj=$(make_tmp_project); _project_md "$proj" $'\r'
  out=$( cd "$proj" && bash "$BUMP" patch 2>&1 ) || fail "bump failed: $out"
  assert_not_contains "$out" "file not found"
  assert_file_contains "$proj/package.json" '"version": "0.2.3"'
}

test_validate_reads_a_crlf_project_md() {
  local proj out; proj=$(make_tmp_project); _project_md "$proj" $'\r'
  out=$( cd "$proj" && bash "$VALIDATE" 2>&1 ) || fail "validate failed: $out"
  assert_not_contains "$out" $'\r'
}

run_tests "$@"
