#!/usr/bin/env bash
# The next action: init.sh / update.sh never spawn an agent CLI. Work that needs
# judgement — filling a fresh PROJECT.md, bringing a PROJECT.md template change
# into the user's copy, merging a kit update that met a local edit — ends the
# run as ONE [AGENT ACTION REQUIRED] prompt between scissor lines, in every mode.
# The kit copy is trimmed to one agent + one skill: a full install is slow on
# Windows/git-bash filesystems.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

AGENT_REL=".claude/agents/cmok.md"
PENDING=".tlk/.conflicts/.tlk/PROJECT.md.oldtemplate"

_project() {
  local proj; proj=$(make_tmp_project); install_kit_into "$proj"
  find "$proj/talaka/agents" -maxdepth 1 -name '*.md' ! -name 'cmok.md' -delete 2>/dev/null || true
  find "$proj/talaka/skills" -mindepth 1 -maxdepth 1 -type d ! -name 'requirements-eliciting' -exec rm -rf {} + 2>/dev/null || true
  printf '%s' "$proj"
}
# Prints init's output; fails the caller's assertion on a non-zero exit.
_init() { ( cd "$1" && shift && bash talaka/shared/lifecycle/tools/init.sh "$@" </dev/null ) 2>&1; }

# What sits between the two scissor lines — the text a user pastes.
_prompt() { awk '/^-------- 8< --------$/{n++; next} n==1' <<< "$1"; }

# ---------------------------------------------------------------------------

test_fresh_install_hands_project_md_to_the_agent() {
  local proj out; proj=$(_project)
  out=$(_init "$proj" --non-interactive) || fail "init failed: $out"
  assert_contains "$out" "[AGENT ACTION REQUIRED]"
  assert_contains "$(_prompt "$out")" "1. Fill in .tlk/PROJECT.md" "PROJECT.md fill is item 1 of the pasteable prompt"
  assert_contains "$(_prompt "$out")" "validate-config.sh"
  # The prompt is the last thing printed — nothing after the closing line.
  local last; last=$(printf '%s\n' "$out" | awk 'NF{l=$0} END{print l}')
  assert_eq "-------- 8< --------" "$last" "the next action ends the output"
}

test_interactive_mode_prints_the_same_prompt_and_runs_no_agent() {
  # The old flow asked "Fill in PROJECT.md automatically using Claude?" and ran
  # claude -p. Now an install without -n prints the prompt like any other.
  local proj out bin; proj=$(_project); bin="$proj/.fakebin"
  mkdir -p "$bin"
  printf '#!/bin/sh\necho CLAUDE_WAS_RUN >> "%s/claude.log"\n' "$proj" > "$bin/claude"; chmod +x "$bin/claude"
  out=$(PATH="$bin:$PATH" _init "$proj" --skip-all) || fail "init failed: $out"
  assert_contains "$(_prompt "$out")" "Fill in .tlk/PROJECT.md"
  assert_file_absent "$proj/claude.log" "no agent CLI is spawned"
}

test_nothing_left_to_do_prints_no_prompt() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  out=$(_init "$proj" --non-interactive) || fail "re-init failed: $out"
  assert_not_contains "$out" "[AGENT ACTION REQUIRED]" "an up-to-date re-run has no next action"
  assert_file_absent "$proj/$PENDING"
}

test_project_template_change_becomes_a_next_action() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  printf -- '- **Brand-new field:** `<value>`\n' >> "$proj/talaka/templates/PROJECT.md.template"
  printf 'MY_LOCAL_EDIT\n' >> "$proj/.tlk/PROJECT.md"

  out=$(_init "$proj" --non-interactive) || fail "update failed: $out"
  assert_file_contains "$proj/.tlk/PROJECT.md" "MY_LOCAL_EDIT"          "the user's copy is never overwritten"
  assert_file_not_contains "$proj/.tlk/PROJECT.md" "Brand-new field"    "the change is the agent's to apply"
  assert_file_exists "$proj/$PENDING"                                   "old template parked"
  assert_file_not_contains "$proj/$PENDING" "Brand-new field"           "parked copy is the OLD template"
  assert_contains "$(_prompt "$out")" "diff -u $PENDING talaka/templates/PROJECT.md.template"
  assert_contains "$(_prompt "$out")" "Then delete $PENDING"
  assert_not_contains "$(_prompt "$out")" "Fill in .tlk/PROJECT.md" "a kept copy is not re-filled"

  # Unapplied: a second template change keeps the OLDEST parked template, so
  # one diff covers both.
  printf -- '- **Second field:** `<value>`\n' >> "$proj/talaka/templates/PROJECT.md.template"
  out=$(_init "$proj" --non-interactive) || fail "second update failed: $out"
  assert_file_not_contains "$proj/$PENDING" "Brand-new field" "oldest unapplied template kept"
  assert_contains "$(_prompt "$out")" "diff -u $PENDING"

  # Applied: the agent deletes the parked file — the action is gone.
  rm -f "$proj/$PENDING"
  out=$(_init "$proj" --non-interactive) || fail "third run failed: $out"
  assert_not_contains "$out" "[AGENT ACTION REQUIRED]" "done once the parked template is deleted"
}

test_install_without_template_snapshot_compares_whole_template() {
  # Installed by a kit that kept only PROJECT_SHA: when the template changed,
  # the old one is unknown, so the action compares against the whole template.
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  rm -f "$proj/.tlk/.base/.tlk/PROJECT.md"
  printf -- '- **Brand-new field:** `<value>`\n' >> "$proj/talaka/templates/PROJECT.md.template"
  out=$(_init "$proj" --non-interactive) || fail "update failed: $out"
  assert_file_exists "$proj/$PENDING"
  assert_contains "$(_prompt "$out")" "predates tracking it"

  # Same template hash as recorded: in step, nothing to do.
  local proj2; proj2=$(_project)
  _init "$proj2" --non-interactive >/dev/null || fail "init failed"
  rm -f "$proj2/.tlk/.base/.tlk/PROJECT.md"
  out=$(_init "$proj2" --non-interactive) || fail "re-init failed: $out"
  assert_file_absent "$proj2/$PENDING" "no snapshot, unchanged template: nothing pending"
  assert_not_contains "$out" "[AGENT ACTION REQUIRED]"
}

test_force_reset_clears_a_pending_template_change() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  printf -- '- **Brand-new field:** `<value>`\n' >> "$proj/talaka/templates/PROJECT.md.template"
  _init "$proj" --non-interactive >/dev/null || fail "update failed"
  assert_file_exists "$proj/$PENDING"
  out=$(_init "$proj" --force --non-interactive) || fail "--force failed: $out"
  assert_file_absent "$proj/$PENDING" "a reset copy is in step with the template"
  assert_file_contains "$proj/.tlk/PROJECT.md" "Brand-new field"
}

test_kit_update_conflict_becomes_a_next_action() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  printf 'OURS_TAIL\n'   >> "$proj/$AGENT_REL"
  printf 'THEIRS_TAIL\n' >> "$proj/talaka/agents/cmok.md"

  out=$(_init "$proj" --non-interactive) || true
  assert_file_exists "$proj/.tlk/.conflicts/$AGENT_REL.newkit"
  assert_contains "$(_prompt "$out")" "changed the same lines of $AGENT_REL"
  assert_contains "$(_prompt "$out")" "Then delete .tlk/.conflicts/$AGENT_REL.newkit"

  # Resolved (here: took the kit's version) and the sidecar deleted: no more prompt.
  cp "$proj/talaka/agents/cmok.md" "$proj/$AGENT_REL"
  rm -f "$proj/.tlk/.conflicts/$AGENT_REL.newkit"
  out=$(_init "$proj" --non-interactive) || true
  assert_not_contains "$out" "$AGENT_REL.newkit"
}

run_tests "$@"
