#!/usr/bin/env bash
# e2e-testing — bundle-leaks.sh finds strings that must not cross between builds.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

SKILL="$KIT_ROOT/skills/e2e-testing"

_seed_dist() {
  local p="$1"
  write_file "$p/dist/background/background.js" <<< 'const p = createFixtureMailProvider(); fetch("https://api.example.com/v1");'
  write_file "$p/dist/pages/popup.js"           <<< 'render(document.body);'
  write_file "$p/dist/pages/popup.html"         <<< '<script src="popup.js"></script>'
  mkdir -p "$p/dist/assets"; printf 'PNG\0createFixtureMailProvider\0' > "$p/dist/assets/icon.png"
}

test_reports_each_pattern_per_file_and_exits_1() {
  local proj out rc; proj=$(make_tmp_project); _seed_dist "$proj"
  out=$( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist/ createFixtureMailProvider api.example.com absent-string ) && rc=0 || rc=$?
  assert_eq 1 "$rc" "a leak exits 1"
  assert_contains "$out" "leak	createFixtureMailProvider	background/background.js"
  assert_contains "$out" "leak	api.example.com	background/background.js"
  assert_not_contains "$out" "icon.png" "binary files are not reported"
  assert_not_contains "$out" "absent-string	" "a pattern with no hit prints no line"
  assert_contains "$out" "LEAKS=2 PATTERNS=3"
}

test_clean_build_exits_0() {
  local proj out rc; proj=$(make_tmp_project); _seed_dist "$proj"
  out=$( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist e2e-fixture-not-a-real-credential ) && rc=0 || rc=$?
  assert_eq 0 "$rc" "nothing found exits 0"
  assert_eq "LEAKS=0 PATTERNS=1" "$out"
}

test_pattern_file_skips_comments_blanks_and_crlf() {
  local proj out rc; proj=$(make_tmp_project); _seed_dist "$proj"
  printf '# fixtures that must not ship\r\n\r\ncreateFixtureMailProvider\r\n' > "$proj/leaks.txt"
  out=$( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist -f leaks.txt ) && rc=0 || rc=$?
  assert_eq 1 "$rc"
  assert_contains "$out" "leak	createFixtureMailProvider	background/background.js" "CRLF stripped from the pattern"
  assert_contains "$out" "LEAKS=1 PATTERNS=1" "comment and blank lines are not patterns"
}

test_patterns_are_fixed_strings() {
  local proj out rc; proj=$(make_tmp_project); _seed_dist "$proj"
  out=$( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist 'api.example.com/v[0-9]' ) && rc=0 || rc=$?
  assert_eq 0 "$rc" "a regex is not interpreted"
}

test_missing_dir_or_patterns_is_a_usage_error() {
  local proj rc; proj=$(make_tmp_project)
  ( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist x ) >/dev/null 2>&1 && rc=0 || rc=$?
  assert_eq 2 "$rc" "missing dir exits 2"
  mkdir -p "$proj/dist"
  ( cd "$proj" && bash "$SKILL/bundle-leaks.sh" dist ) >/dev/null 2>&1 && rc=0 || rc=$?
  assert_eq 2 "$rc" "no patterns exits 2"
}

run_tests "$@"
