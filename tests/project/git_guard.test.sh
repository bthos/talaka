#!/usr/bin/env bash
# Tests for shared/project/tools/git-guard.sh — the PreToolUse hook that keeps the
# commit agent from discarding uncommitted work (issue #130).
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

GUARD="$KIT_ROOT/shared/project/tools/git-guard.sh"

# _guard JSON-ESCAPED-COMMAND → prints the hook's exit code (2 = blocked).
_guard() {
  local rc=0
  printf '{"tool_name":"Bash","tool_input":{"command":"%s","description":"git reset --hard"}}' "$1" \
    | bash "$GUARD" >/dev/null 2>&1 || rc=$?
  printf '%s' "$rc"
}

test_commands_that_discard_work_are_blocked() {
  local proj c; proj=$(make_tmp_project); cd "$proj" || return 1
  : > tracked.txt
  while IFS= read -r c; do
    [ -n "$c" ] && assert_eq "2" "$(_guard "$c")" "blocked: $c"
  done <<'CASES'
git reset --hard
git reset --hard HEAD~1
git -C sub -c a.b=c reset --hard
git status && git reset --hard
git status\ngit reset --hard
(git reset --hard)
bash -c \"git reset --hard\"
GIT_TRACE=1 git reset --merge
git checkout .
git checkout -- src/a.txt
git checkout HEAD -- .
git checkout tracked.txt
git checkout -f main
git switch --discard-changes main
git restore .
git restore --staged --worktree a.txt
git clean -fd
git clean -xdf
git stash drop
git stash clear
git rm -rf src
rm -f .git/index.lock
CASES
}

test_ordinary_commit_work_passes() {
  local proj c; proj=$(make_tmp_project); cd "$proj" || return 1
  while IFS= read -r c; do
    [ -n "$c" ] && assert_eq "0" "$(_guard "$c")" "allowed: $c"
  done <<'CASES'
git status --porcelain
git add src/a.txt src/b.txt
git commit -F .tlk/scratch/commit-msg.txt
git commit -m \"docs: never run git reset --hard\"
git reset
git reset HEAD a.txt
git reset --soft HEAD~1
git restore --staged a.txt
git checkout -b feature/x
git checkout main
git switch main
git clean -nd
git stash list
git rm -f --cached a.txt
rm -f .tlk/scratch/commit-msg.txt
ls -la .git/index.lock
CASES
}

test_the_block_message_says_what_to_do_instead() {
  local out
  out=$(printf '{"tool_input":{"command":"git reset --hard"}}' | bash "$GUARD" 2>&1) || true
  assert_contains "$out" "git reset --hard"
  assert_contains "$out" "blocked"
}

test_unreadable_input_is_let_through() {
  local rc=0
  printf 'not json' | bash "$GUARD" || rc=$?
  assert_eq "0" "$rc"
}

test_zlydni_wires_the_guard() {
  local fm; fm=$(awk 'NR > 1 && /^---$/ { exit } { print }' "$KIT_ROOT/agents/zlydni.md")
  assert_contains "$fm" "PreToolUse:"
  assert_contains "$fm" "talaka/shared/project/tools/git-guard.sh"
}

run_tests "$@"
