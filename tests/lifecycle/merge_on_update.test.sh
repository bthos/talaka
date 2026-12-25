#!/usr/bin/env bash
# End-to-end tests for merge-on-update: init.sh snapshots a merge base under
# .tlk/.base/ and a later init (an "update") reconciles local edits with the
# fresh kit source via 3-way merge instead of skipping or clobbering. The
# per-file/tree merge algorithm itself is unit-tested in merge_helpers.test.sh;
# these assert the install-helpers glue. The kit copy is trimmed to one agent +
# one skill because a full install is slow on Windows/git-bash filesystems.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

AGENT_REL=".claude/agents/cmok.md"
SKILL_REL=".claude/skills/requirements-eliciting/SKILL.md"

_project() {
  local proj; proj=$(make_tmp_project); install_kit_into "$proj"
  # Keep only one agent + one skill so each init is a few files, not ~19 trees.
  find "$proj/talaka/agents" -maxdepth 1 -name '*.md' ! -name 'cmok.md' -delete 2>/dev/null || true
  find "$proj/talaka/skills" -mindepth 1 -maxdepth 1 -type d ! -name 'requirements-eliciting' -exec rm -rf {} + 2>/dev/null || true
  printf '%s' "$proj"
}
_init() { ( cd "$1" && shift && bash talaka/shared/lifecycle/tools/init.sh "$@" </dev/null ) >/dev/null 2>&1; }

_insert_top() { local f="$1" text="$2" t; t=$(mktemp); { head -n1 "$f"; printf '%s\n' "$text"; tail -n +2 "$f"; } > "$t"; mv "$t" "$f"; }
_append()     { printf '%s\n' "$2" >> "$1"; }

# ---------------------------------------------------------------------------

test_fresh_install_seeds_base() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  assert_file_exists "$proj/.tlk/.base/$AGENT_REL" "agent merge base snapshotted"
  assert_file_exists "$proj/.tlk/.base/$SKILL_REL" "skill merge base snapshotted"
  assert_ok cmp -s "$proj/.tlk/.base/$AGENT_REL" "$proj/$AGENT_REL"
}

test_nonoverlapping_edits_merge_clean() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"

  # Local edits at end; simulated new-kit edits near the top → no overlap.
  # Exercises both install_kit_copy_file (agent) and install_kit_copy_tree (skill).
  _append     "$proj/$AGENT_REL"                                   "LOCAL_AGENT_END"
  _insert_top "$proj/talaka/agents/cmok.md"                        "KIT_AGENT_TOP"
  _append     "$proj/$SKILL_REL"                                   "LOCAL_SKILL_END"
  _insert_top "$proj/talaka/skills/requirements-eliciting/SKILL.md" "KIT_SKILL_TOP"

  _init "$proj" --non-interactive || fail "re-init (update) failed"

  assert_file_contains     "$proj/$AGENT_REL" "LOCAL_AGENT_END" "agent local edit preserved"
  assert_file_contains     "$proj/$AGENT_REL" "KIT_AGENT_TOP"   "agent kit update applied"
  assert_file_not_contains "$proj/$AGENT_REL" "<<<<<<<"         "agent clean merge, no markers"
  assert_file_contains     "$proj/$SKILL_REL" "LOCAL_SKILL_END" "skill local edit preserved"
  assert_file_contains     "$proj/$SKILL_REL" "KIT_SKILL_TOP"   "skill kit update applied"
  assert_file_not_contains "$proj/$SKILL_REL" "<<<<<<<"         "skill clean merge, no markers"
  # Base advanced to the new kit version.
  assert_file_contains "$proj/.tlk/.base/$AGENT_REL" "KIT_AGENT_TOP" "agent base advanced"
}

test_overlapping_conflict_skip_keeps_local() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"

  # Both sides append a different line at EOF → overlapping insert → conflict.
  _append "$proj/$AGENT_REL"            "OURS_TAIL"
  _append "$proj/talaka/agents/cmok.md" "THEIRS_TAIL"

  _init "$proj" --non-interactive   # skip/non-interactive
  assert_file_contains     "$proj/$AGENT_REL" "OURS_TAIL"   "local kept on skip-conflict"
  assert_file_not_contains "$proj/$AGENT_REL" "THEIRS_TAIL" "kit not merged on skip-conflict"
  assert_file_exists       "$proj/.tlk/.conflicts/$AGENT_REL.newkit" "incoming kit saved to sidecar"
  assert_file_not_contains "$proj/.tlk/.base/$AGENT_REL" "THEIRS_TAIL" "base NOT advanced on unresolved conflict"
}

test_force_takes_kit_on_conflict() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  _append "$proj/$AGENT_REL"            "OURS_TAIL"
  _append "$proj/talaka/agents/cmok.md" "THEIRS_TAIL"

  _init "$proj" --force --non-interactive
  assert_file_contains     "$proj/$AGENT_REL" "THEIRS_TAIL" "--force takes kit version"
  assert_file_not_contains "$proj/$AGENT_REL" "OURS_TAIL"   "--force discards local"
}

test_update_does_not_wait_on_an_open_stdin() {
  # #143: an agent's shell can leave stdin open on a pipe nobody writes to.
  local proj n=0 pid; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  mkfifo "$proj/in" 2>/dev/null || { skip_test "no mkfifo"; return; }
  exec 7<>"$proj/in"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --no-pull <&7 >out.log 2>&1; echo $? > rc ) &
  pid=$!
  while [ ! -s "$proj/rc" ] && [ "$n" -lt 120 ]; do sleep 1; n=$((n + 1)); done
  exec 7>&-
  if [ ! -s "$proj/rc" ]; then kill "$pid" 2>/dev/null; fail "update still running after ${n}s"; return; fi
  assert_eq "0" "$(cat "$proj/rc")" "update finished"
  assert_file_contains "$proj/out.log" "Next steps" "it got past the component list"
}

test_unchanged_copy_and_base_are_not_rewritten() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  local before; before=$(grep requirements-eliciting "$proj/.tlk/.talaka.files")
  touch -t 202001010000 "$proj/.tlk/.base/$SKILL_REL"
  : > "$proj/ref"; touch -t 202101010000 "$proj/ref"
  _init "$proj" --non-interactive || fail "re-init failed"
  if [ "$proj/.tlk/.base/$SKILL_REL" -nt "$proj/ref" ]; then fail "merge base rewritten although nothing changed"; fi
  assert_eq "$before" "$(grep requirements-eliciting "$proj/.tlk/.talaka.files")" "manifest hash unchanged"
}

test_stale_manifest_hash_after_a_killed_update_is_repaired() {
  # Copies and bases are written at once, the manifest only at the end (#141).
  local proj want; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  want=$(grep requirements-eliciting "$proj/.tlk/.talaka.files")
  sed 's/\(requirements-eliciting[[:space:]]\).*/\1deadbeef/' "$proj/.tlk/.talaka.files" > "$proj/m"
  cp "$proj/m" "$proj/.tlk/.talaka.files"
  _init "$proj" --non-interactive || fail "re-init failed"
  assert_eq "$want" "$(grep requirements-eliciting "$proj/.tlk/.talaka.files")" "the hash is the installed copy's again"
}

test_kit_refresh_leaves_no_staging_copy() {
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  mkdir -p "$proj/.tlk/.base/.staging/junk"   # what a killed update leaves
  _append "$proj/talaka/skills/requirements-eliciting/SKILL.md" "KIT_NEW_LINE"
  _init "$proj" --non-interactive || fail "re-init failed"
  assert_file_contains "$proj/$SKILL_REL" "KIT_NEW_LINE" "kit update applied"
  if [ -e "$proj/.tlk/.base/.staging" ]; then fail "staging copy left behind"; fi
  if [ -e "$proj/.claude/skills/requirements-eliciting/junk" ]; then fail "stale staging content installed"; fi
}

# _stick PROJ — the installer of the tlk command (it runs without jq) never returns, like a child of a
# failed Git Bash fork (#141, #143). It ignores SIGTERM
# and writes a line to stuck.beat each second it lives.
_stick() {
  cat > "$1/talaka/shared/lifecycle/tools/install-cli.sh" <<'EOF'
#!/usr/bin/env bash
trap '' TERM
while :; do echo . >> stuck.beat; sleep 1; done
EOF
}
# _assert_no_beat PROJ MSG — not kill -0: a killed orphan may stay a zombie.
_assert_no_beat() {
  local before; before=$(wc -l < "$1/stuck.beat")
  sleep 3
  assert_eq "$before" "$(wc -l < "$1/stuck.beat")" "$2"
}

test_stuck_update_stops_and_can_be_run_again() {
  local proj rc=0 out start=$SECONDS; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  cp "$proj/talaka/shared/lifecycle/tools/install-cli.sh" "$proj/cli.bak"
  _stick "$proj"
  _append "$proj/talaka/skills/requirements-eliciting/SKILL.md" "KIT_NEW_LINE"
  out=$( cd "$proj" && TALAKA_UPDATE_TIMEOUT=5 bash talaka/shared/lifecycle/tools/update.sh --no-pull </dev/null 2>&1 ) || rc=$?
  assert_eq "124" "$rc" "a stuck update exits 124"
  assert_contains "$out" "Update stopped" "and says so"
  assert_contains "$out" "Last output:" "and where it stopped"
  [ $((SECONDS - start)) -lt 90 ] || fail "took $((SECONDS - start))s to stop"
  assert_file_exists "$proj/stuck.beat" "it reached the stuck installer"
  _assert_no_beat "$proj" "the stuck process was stopped"

  cp "$proj/cli.bak" "$proj/talaka/shared/lifecycle/tools/install-cli.sh"
  rc=0
  out=$( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --no-pull </dev/null 2>&1 ) || rc=$?
  assert_eq "0" "$rc" "the next run finishes"
  assert_contains "$out" "Next steps" "to the end"
  assert_file_contains "$proj/$SKILL_REL" "KIT_NEW_LINE" "with the kit update applied"
}

test_stopping_the_update_stops_what_it_started() {
  # init runs in its own process group, so a signal to update.sh must reach it.
  local proj pid n=0; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  _stick "$proj"
  ( cd "$proj" && exec bash talaka/shared/lifecycle/tools/update.sh --no-pull </dev/null >out.log 2>&1 ) &
  pid=$!
  while [ ! -s "$proj/stuck.beat" ] && [ "$n" -lt 60 ]; do sleep 1; n=$((n + 1)); done
  assert_file_exists "$proj/stuck.beat" "it reached the stuck installer"
  kill -TERM "$pid"; wait "$pid" 2>/dev/null
  _assert_no_beat "$proj" "init's child was stopped with the update"
}

test_update_passes_on_the_exit_code() {
  local proj rc=0; proj=$(_project)
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --no-pull --strict </dev/null >/dev/null 2>&1 ) || rc=$?
  assert_eq "4" "$rc" "--strict still exits 4"
}

test_failed_copy_does_not_advance_the_base() {
  # A base newer than the copy turns the old text into "the user's edit" (#141).
  local proj; proj=$(_project)
  _init "$proj" --non-interactive || fail "init failed"
  _append "$proj/talaka/skills/requirements-eliciting/SKILL.md" "KIT_NEW_LINE"
  mkdir "$proj/bin"
  cat > "$proj/bin/cp" <<'EOF'
#!/usr/bin/env bash
case "$*" in *.staging*) exit 1 ;; esac
PATH="${PATH#*:}" exec cp "$@"
EOF
  chmod +x "$proj/bin/cp"
  PATH="$proj/bin:$PATH" _init "$proj" --non-interactive
  assert_file_not_contains "$proj/.tlk/.base/$SKILL_REL" "KIT_NEW_LINE" "base stays with the copy"
  _init "$proj" --non-interactive || fail "re-init failed"
  assert_file_contains "$proj/$SKILL_REL" "KIT_NEW_LINE" "the next run applies the update"
}

run_tests "$@"
