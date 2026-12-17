#!/usr/bin/env bash
# The metrics toolchain (.tlk/autoresearch/tools/) is installed by default, not
# only with --with-autoresearch: agent prompts call record-metrics.sh and
# estimate.sh on every feature (#123). --no-metrics turns it off and is
# remembered across updates; --with-metrics turns it back on.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

_proj() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  find "$proj/talaka/agents" -maxdepth 1 -name '*.md' ! -name 'cmok.md' -delete 2>/dev/null || true
  find "$proj/talaka/skills" -mindepth 1 -maxdepth 1 -type d ! -name 'requirements-eliciting' -exec rm -rf {} + 2>/dev/null || true
  printf '%s' "$proj"
}
_init() { ( cd "$1" && env -u ARTEFACTS_DIR bash talaka/shared/lifecycle/tools/init.sh -n "${@:2}" ) </dev/null 2>&1; }

_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent"
  return 1
}

test_plain_init_installs_metrics_without_autoresearch() {
  _need_jq || return
  local proj out; proj=$(_proj)
  out=$(_init "$proj") || fail "init failed: $out"
  assert_file_exists "$proj/.tlk/autoresearch/tools/record-metrics.sh"
  assert_file_exists "$proj/.tlk/autoresearch/tools/estimate.sh"
  assert_file_absent "$proj/.tlk/autoresearch/program.md" "AutoResearch itself stays opt-in"
  assert_contains "$out" "Metrics & estimates:"
}

test_no_metrics_removes_and_is_remembered() {
  _need_jq || return
  local proj out; proj=$(_proj)
  _init "$proj" >/dev/null || fail "first init failed"
  out=$(_init "$proj" --no-metrics) || fail "init --no-metrics failed: $out"
  assert_file_absent "$proj/.tlk/autoresearch/tools/estimate.sh" "removed"
  assert_file_contains "$proj/.tlk/.talaka.cfg" "METRICS=off"
  out=$(_init "$proj") || fail "re-init failed: $out"
  assert_file_absent "$proj/.tlk/autoresearch/tools/estimate.sh" "a plain update keeps it off"
  out=$(_init "$proj" --with-metrics) || fail "init --with-metrics failed: $out"
  assert_file_exists "$proj/.tlk/autoresearch/tools/estimate.sh" "back on"
  assert_file_not_contains "$proj/.tlk/.talaka.cfg" "METRICS=off"
}

test_no_metrics_keeps_an_edited_copy() {
  _need_jq || return
  command -v git >/dev/null 2>&1 || { skip_test "git absent"; return; }
  local proj; proj=$(_proj)
  _init "$proj" >/dev/null || fail "first init failed"
  printf '\n# project tweak\n' >> "$proj/.tlk/autoresearch/tools/estimate.sh"
  _init "$proj" --no-metrics >/dev/null || fail "init --no-metrics failed"
  assert_file_contains "$proj/.tlk/autoresearch/tools/estimate.sh" "# project tweak" "an edit is never deleted"
  assert_file_absent "$proj/.tlk/autoresearch/tools/record-metrics.sh" "an unedited copy is"
}

test_without_jq_metrics_stay_off() {
  local proj out; proj=$(_proj)
  out=$(_KIT_ASSUME_MISSING="jq" _init "$proj") || fail "init failed: $out"
  assert_file_absent "$proj/.tlk/autoresearch/tools/record-metrics.sh"
}

run_tests "$@"
