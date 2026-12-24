#!/usr/bin/env bash
# The next action: init.sh / update.sh never spawn an agent CLI. Work that needs
# judgement — filling PROJECT.md, bringing a PROJECT.md template change into the
# user's copy, merging a kit update that met a local edit — ends the run as ONE
# [AGENT ACTION REQUIRED] prompt between scissor lines, in every mode. next.sh
# works it out from disk, so it stays until done: tlk next, the refusal of a
# stage-2 action, the statusline and the managed block all point at it.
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

_tlk()  { bash "$1/talaka/kit.sh" "${@:2}"; }
_next() { ( cd "$1" && shift && bash talaka/shared/lifecycle/tools/next.sh "$@" </dev/null ) 2>&1; }

# Fill the required PROJECT.md fields the way an agent would.
_fill() {
  local f="$1/.tlk/PROJECT.md" line out="" label
  while IFS= read -r line || [ -n "$line" ]; do
    for label in "Test command:" "Build command:"; do
      [[ "$line" == "- **$label**"* ]] && line="- **$label** \`true\`"
    done
    [[ "$line" == "- **Version files:**"* ]] && line="- **Version files:** \`none\`"
    out+="$line"$'\n'
  done < "$f"
  printf '%s' "$out" > "$f"
}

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

test_unfilled_project_md_stays_a_next_action() {
  # Derived from disk, not from "this run created it": skipping the prompt
  # once does not lose it.
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  out=$(_init "$proj" --non-interactive) || fail "re-init failed: $out"
  assert_contains "$(_prompt "$out")" "Fill in .tlk/PROJECT.md"
  assert_contains "$(_prompt "$out")" "MISSING  Test command:" "names the fields still to fill"
}

test_nothing_left_to_do_prints_no_prompt() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  _fill "$proj"
  out=$(_init "$proj" --non-interactive) || fail "re-init failed: $out"
  assert_not_contains "$out" "[AGENT ACTION REQUIRED]" "an up-to-date re-run has no next action"
  assert_file_absent "$proj/$PENDING"
}

test_project_template_change_becomes_a_next_action() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  _fill "$proj"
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
  _fill "$proj2"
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
  _fill "$proj"
  printf 'OURS_TAIL\n'   >> "$proj/$AGENT_REL"
  printf 'THEIRS_TAIL\n' >> "$proj/talaka/agents/cmok.md"

  out=$(_init "$proj" --non-interactive) || true
  assert_file_exists "$proj/.tlk/.conflicts/$AGENT_REL.newkit"
  assert_contains "$(_prompt "$out")" "changed the same lines of $AGENT_REL"
  assert_contains "$(_prompt "$out")" "update.sh --resolve --ours $AGENT_REL"

  # Merged by hand into other words and recorded as settled: the next update
  # neither asks again nor meets the same conflict.
  sed 's/OURS_TAIL/BOTH_TAIL/' "$proj/$AGENT_REL" > "$proj/m" && cp "$proj/m" "$proj/$AGENT_REL"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --resolve --ours "$AGENT_REL" ) >/dev/null || fail "--resolve failed"
  out=$(_init "$proj" --non-interactive) || true
  assert_not_contains "$out" "$AGENT_REL.newkit"
  assert_file_contains "$proj/$AGENT_REL" "BOTH_TAIL"
}

test_conflict_markers_left_in_an_installed_file() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  _fill "$proj"
  printf '<<<<<<< ours\nA\n=======\nB\n>>>>>>> kit\n' >> "$proj/$AGENT_REL"
  out=$(_next "$proj")
  assert_contains "$(_prompt "$out")" "Resolve the merge conflict markers (<<<<<<< … >>>>>>>) in $AGENT_REL"
}

test_strict_exits_4_while_something_is_left() {
  local proj rc=0 out; proj=$(_project)
  out=$(_init "$proj" --non-interactive --strict) || rc=$?
  assert_eq 4 "$rc" "init --strict with PROJECT.md unfilled"
  assert_file_exists "$proj/.claude/agents/cmok.md" "the install itself still happened"
  assert_contains "$out" "[AGENT ACTION REQUIRED]"

  _fill "$proj"
  rc=0; _init "$proj" --non-interactive --strict >/dev/null || rc=$?
  assert_eq 0 "$rc" "nothing left: --strict passes"

  rc=0; ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --no-pull --strict </dev/null ) >/dev/null 2>&1 || rc=$?
  assert_eq 0 "$rc" "update.sh forwards --strict (and still runs init non-interactively)"
}

test_next_command_and_count() {
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  assert_eq 1 "$(_next "$proj" --count)" "one action: fill PROJECT.md"
  out=$(_tlk "$proj" next </dev/null 2>&1) || fail "tlk next failed: $out"
  assert_contains "$(_prompt "$out")" "Fill in .tlk/PROJECT.md"

  _fill "$proj"
  assert_eq 0 "$(_next "$proj" --count)"
  out=$(_next "$proj")
  assert_eq "" "$out" "nothing left: next prints nothing"
}

test_stage_refusal_prints_what_is_left() {
  # `tlk status` before PROJECT.md is filled used to say only "requires stage >= 2".
  local proj out rc=0; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  out=$(_tlk "$proj" status </dev/null 2>&1) || rc=$?
  assert_ne 0 "$rc" "status still refused"
  assert_contains "$(_prompt "$out")" "Fill in .tlk/PROJECT.md"
}

test_managed_block_points_agents_at_next() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  assert_file_contains "$proj/CLAUDE.md" "talaka/kit.sh next"
  assert_file_contains "$proj/AGENTS.md" "talaka/kit.sh next"
}

test_statusline_shows_unfinished_setup() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  local proj out; proj=$(_project)
  _init "$proj" --non-interactive >/dev/null || fail "init failed"
  _sl() { printf '{"workspace":{"project_dir":"%s"}}' "$proj" | bash "$proj/talaka/statusline/tools/statusline.sh" 2>/dev/null; }
  out=$(_sl)
  assert_contains "$out" "setup: 1 left → tlk next" "unfilled PROJECT.md"
  _fill "$proj"
  mkdir -p "$proj/.tlk/.conflicts/.tlk"; : > "$proj/$PENDING"
  mkdir -p "$proj/.tlk/.conflicts/.claude/agents"; : > "$proj/.tlk/.conflicts/$AGENT_REL.newkit"
  out=$(_sl)
  assert_contains "$out" "setup: 2 left" "parked template + kit update"
  rm -rf "$proj/.tlk/.conflicts"
  out=$(_sl)
  assert_not_contains "$out" "setup:" "nothing left: no badge"
}

run_tests "$@"
