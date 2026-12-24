#!/usr/bin/env bash
# shared/project/tools/bump-version.sh — every file kind, and what it skips.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

BUMP="$KIT_ROOT/shared/project/tools/bump-version.sh"

_project() {  # _project FILES — a project whose Version files are FILES
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk"
  printf -- '- **Version files:** `%s`\n' "$1" > "$proj/.tlk/PROJECT.md"
  printf '{\n  "name": "x",\n  "version": "1.2.9"\n}\n' > "$proj/package.json"
  printf '[package]\nname = "x"\nversion   =  "1.2.9"\n\n[dep]\nversion = "7.0.0"\n' > "$proj/Cargo.toml"
  printf '%s' "$proj"
}

test_patch_and_minor_in_json_and_toml() {
  local proj out; proj=$(_project "package.json, Cargo.toml")
  out=$( cd "$proj" && bash "$BUMP" patch 2>&1 ) || fail "bump failed: $out"
  assert_contains "$out" "package.json: 1.2.9 → 1.2.10"
  assert_contains "$out" "Cargo.toml: 1.2.9 → 1.2.10"
  assert_file_contains "$proj/package.json" '"version": "1.2.10"'
  assert_file_contains "$proj/Cargo.toml" 'version = "1.2.10"' "blanks around = do not stop the bump"
  assert_file_contains "$proj/Cargo.toml" 'version = "7.0.0"' "another table's version is left alone"
  ( cd "$proj" && bash "$BUMP" minor >/dev/null 2>&1 )
  assert_file_contains "$proj/package.json" '"version": "1.3.0"'
  assert_file_contains "$proj/Cargo.toml" 'version = "1.3.0"'
  assert_file_absent "$proj/package.json.bak"
  assert_file_absent "$proj/Cargo.toml.bak"
}

test_missing_file_and_missing_version_are_skipped() {
  local proj out; proj=$(_project "nope.json,bare.json,bare.toml,package.json")
  echo '{}' > "$proj/bare.json"; echo 'name = "x"' > "$proj/bare.toml"
  out=$( cd "$proj" && bash "$BUMP" patch 2>&1 ) || fail "bump failed: $out"
  assert_contains "$out" "SKIP nope.json — file not found"
  assert_contains "$out" "SKIP bare.json"
  assert_contains "$out" "SKIP bare.toml"
  assert_file_contains "$proj/package.json" '"version": "1.2.10"' "the rest still gets bumped"
}

test_validate_warns_about_a_version_file_without_a_version() {
  # Issue #138: the setting looked fine and nothing was ever bumped.
  local proj out; proj=$(_project "bare.json, nope.json, package.json, Cargo.toml")
  echo '{}' > "$proj/bare.json"
  printf -- '- **Test command:** `true`\n- **Build command:** `true`\n' >> "$proj/.tlk/PROJECT.md"
  out=$( cd "$proj" && bash "$KIT_ROOT/shared/project/tools/validate-config.sh" 2>&1 ) || fail "a warning must not fail validation: $out"
  assert_contains "$out" "Version files: bare.json holds no version"
  assert_contains "$out" "Version files: nope.json not found"
  assert_not_contains "$out" "Version files: package.json"
  assert_not_contains "$out" "Version files: Cargo.toml"
}

run_tests "$@"
