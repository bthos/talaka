#!/usr/bin/env bash
# update.sh --resolve (resolve.sh): settle the kit updates parked in
# .tlk/.conflicts/ because they met a local edit (#106). The conflicts are laid
# out by hand — merge_on_update.test.sh covers how an update makes them.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

AGENT=".claude/agents/cmok.md"
SKILL=".claude/skills/demo"

# An agent file and a skill folder, each changed on both sides.
_project() {
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/talaka"
  cp -R "$KIT_ROOT/shared" "$KIT_ROOT/templates" "$proj/talaka/"
  cp "$KIT_ROOT/kit.sh" "$proj/talaka/"
  printf 'one\nBASE\nthree\n' | write_file "$proj/.tlk/.base/$AGENT"
  printf 'one\nMINE\nthree\n' | write_file "$proj/$AGENT"
  printf 'one\r\nKIT\r\nthree\r\n' | write_file "$proj/.tlk/.conflicts/$AGENT.newkit"
  printf 'a\nBASE\n' | write_file "$proj/.tlk/.base/$SKILL/SKILL.md"
  printf 'a\nMINE\n' | write_file "$proj/$SKILL/SKILL.md"
  printf 'a\nKIT\n'  | write_file "$proj/.tlk/.conflicts/$SKILL.newkit/SKILL.md"
  printf 'new\n'     | write_file "$proj/.tlk/.conflicts/$SKILL.newkit/extra.md"
  printf '%s\told\n%s\told\n' "$AGENT" "$SKILL" > "$proj/.tlk/.talaka.files"
  printf '%s' "$proj"
}
_res() { local p="$1"; shift; ( cd "$p" && bash talaka/shared/lifecycle/tools/update.sh --resolve "$@" ) 2>&1; }

test_without_a_terminal_it_lists() {
  local proj out; proj=$(_project)
  out=$(_res "$proj" </dev/null)
  assert_contains "$out" "waiting for a decision: 2"
  assert_contains "$out" "$AGENT"
  assert_contains "$out" "$SKILL"
  assert_file_contains "$proj/$AGENT" "MINE" "nothing changed"
}

test_diff_shows_both_sides_without_cr_noise() {
  local proj out; proj=$(_project)
  out=$(_res "$proj" --diff "$AGENT")
  assert_contains "$out" "+MINE"
  assert_contains "$out" "+KIT"
  assert_not_contains "$out" "-one" "a CRLF kit file differs only where it says something else"
  out=$(_res "$proj" --diff "$SKILL")
  assert_contains "$out" "extra.md" "a file the kit added"
}

test_ours_keeps_the_copy_and_moves_the_base() {
  local proj; proj=$(_project)
  assert_ok _res "$proj" --ours "$AGENT"
  assert_file_contains "$proj/$AGENT" "MINE"
  assert_file_contains "$proj/.tlk/.base/$AGENT" "KIT" "the next update merges from here"
  assert_file_absent "$proj/.tlk/.conflicts/$AGENT.newkit"
  assert_eq "1" "$(grep -c "^$AGENT" "$proj/.tlk/.talaka.files")" "one manifest row"
  assert_file_not_contains "$proj/.tlk/.talaka.files" "$AGENT	old" "with the hash of the copy"
  assert_ok _res "$proj" --ours "$SKILL/"
  assert_file_contains "$proj/$SKILL/SKILL.md" "MINE"
  assert_file_exists "$proj/.tlk/.base/$SKILL/extra.md"
  assert_file_absent "$proj/.tlk/.conflicts/$SKILL.newkit"
}

test_ours_refuses_leftover_markers() {
  local proj; proj=$(_project)
  printf '<<<<<<< a\nx\n=======\ny\n>>>>>>> b\n' > "$proj/$AGENT"
  local rc=0; _res "$proj" --ours "$AGENT" >/dev/null || rc=$?
  assert_eq "1" "$rc"
  assert_file_exists "$proj/.tlk/.conflicts/$AGENT.newkit"
}

test_theirs_takes_the_kit() {
  local proj; proj=$(_project)
  assert_ok _res "$proj" --theirs "$AGENT"
  assert_file_contains "$proj/$AGENT" "KIT"
  assert_ok _res "$proj" --theirs "$SKILL"
  assert_file_exists "$proj/$SKILL/extra.md"
  assert_file_not_contains "$proj/$SKILL/SKILL.md" "MINE"
  assert_contains "$(_res "$proj" </dev/null)" "No update conflicts wait"
}

test_asking_edit_and_leave() {
  local proj out rc=0; proj=$(_project)
  # First an editor that leaves the markers, then one that settles them.
  cat > "$proj/ed.sh" <<'ED'
#!/usr/bin/env bash
if [ -e "$0.ran" ]; then printf 'one\nBOTH\nthree\n' > "$1"; else : > "$0.ran"; cp "$1" "$0.saw"; fi
ED
  out=$(printf 'e\ne\nl\n' | EDITOR="bash $proj/ed.sh" _res "$proj" --ask) || rc=$?
  assert_contains "$out" "Markers are left"
  assert_file_contains "$proj/ed.sh.saw" "<<<<<<< your copy" "sides are named"
  assert_file_contains "$proj/ed.sh.saw" ">>>>>>> kit, now"
  assert_file_contains "$proj/$AGENT" "BOTH" "the merge is installed"
  assert_file_absent "$proj/.tlk/.conflicts/$AGENT.newkit"
  assert_file_contains "$proj/$SKILL/SKILL.md" "MINE" "left alone"
  assert_file_exists "$proj/.tlk/.conflicts/$SKILL.newkit/SKILL.md"
  assert_eq "1" "$rc" "something still waits"
}

test_bad_arguments() {
  local proj rc=0; proj=$(_project)
  _res "$proj" --ours .claude/agents/nope.md >/dev/null || rc=$?
  assert_eq "2" "$rc" "nothing waits for it"
  rc=0; _res "$proj" --theirs ../.. >/dev/null || rc=$?
  assert_eq "2" "$rc" "only a listed path is ever touched"
  rc=0; _res "$proj" --ours >/dev/null || rc=$?
  assert_eq "2" "$rc" "no path"
}

run_tests "$@"
