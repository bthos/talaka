#!/usr/bin/env bash
# Tests for shared/feedback/tools/kit-issue.sh — local field reports about the
# kit, and the user-gated path that turns one into a GitHub issue.
#
# gh is always a stub on PATH: these tests must never reach github.com.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

# A project with the kit copied in at <proj>/talaka, plus a stub gh. Echoes the root.
_proj() {
  local proj; proj=$(make_tmp_project)
  # Only shared/ — the tool needs lib.sh and nothing else, and a full kit copy
  # per test is most of this file's runtime on Git Bash.
  mkdir -p "$proj/talaka" "$proj/.stub-bin"
  cp -R "$KIT_ROOT/shared" "$proj/talaka/"
  write_file "$proj/.stub-bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_CALLS"
case "$1 $2" in
  "issue list")   printf '%s' "${GH_SIMILAR:-}" ;;
  "issue create") printf 'https://github.com/bthos/talaka/issues/42\n' ;;
esac
EOF
  chmod +x "$proj/.stub-bin/gh"
  printf '%s' "$proj"
}

# _ki PROJ ARGS... — run the tool from PROJ with the stub gh first on PATH.
_ki() {
  local proj="$1"; shift
  ( cd "$proj" && PATH="$proj/.stub-bin:$PATH" GH_CALLS="$proj/.gh-calls" \
      bash talaka/shared/feedback/tools/kit-issue.sh "$@" )
}

_add_slow() {
  _ki "$1" add --kind slow --title "${2:-log.sh takes 40s per write}" \
    --what "log.sh blocked for 41s" --expected "under 1s" \
    --command "talaka/memory/tools/log.sh --type tool x" \
    --evidence "time: 41.2s, 40.8s, 39.9s" --by cmok
}

test_add_records_a_pending_entry_with_every_field() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_exists "$f"
  assert_file_contains "$f" "## KI-001: log.sh takes 40s per write"
  local field
  for field in Status Kind "Reported by" "First seen" "Last seen" Seen "Kit version" \
               Platform Command "What happened" Expected Evidence Issue; do
    assert_file_contains "$f" "- **$field:** " "entry carries $field"
  done
  assert_file_contains "$f" "- **Status:** pending"
  assert_file_contains "$f" "- **Reported by:** cmok"
}

test_same_title_bumps_seen_instead_of_duplicating() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  local out; out=$(_add_slow "$proj" "LOG.SH takes 40s per write" 2>&1)
  assert_contains "$out" "KI-001 already pending — seen 2 times"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Seen:** 2"
  assert_file_not_contains "$proj/.tlk/kit-issues.md" "## KI-002"
}

test_new_title_gets_the_next_id() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  _add_slow "$proj" "promote.sh hangs" >/dev/null 2>&1
  assert_file_contains "$proj/.tlk/kit-issues.md" "## KI-002: promote.sh hangs"
}

test_slow_without_measured_evidence_is_refused() {
  local proj; proj=$(_proj)
  local rc=0
  _ki "$proj" add --kind slow --title "feels slow" --what "slow" --expected "fast" >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "a slowness report needs a measurement"
  assert_file_absent "$proj/.tlk/kit-issues.md" "nothing recorded"
}

test_unknown_kind_is_refused() {
  local proj; proj=$(_proj)
  assert_fail _ki "$proj" add --kind vibes --title t --what w --expected e
}

test_project_root_and_home_are_redacted() {
  local proj; proj=$(_proj)
  _ki "$proj" add --kind wrong-location --title "stray dir" \
    --what "record-metrics created $proj/2026-08-10-x/metrics.jsonl" \
    --expected "row under .tlk/features" >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_contains "$f" "<project>/2026-08-10-x/metrics.jsonl"
  assert_file_not_contains "$f" "$proj/2026-08-10-x"
}

test_windows_forms_of_the_project_root_are_redacted() {
  command -v cygpath >/dev/null 2>&1 || { skip_test "no cygpath (not Git Bash)"; return; }
  local proj; proj=$(_proj)
  local mixed; mixed=$(cygpath -m "$proj")
  local win="${mixed//\//\\}"
  _ki "$proj" add --kind error --title "win paths" \
    --what "failed in $mixed/a and in $win\\b" --expected e >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_not_contains "$f" "$mixed"
  assert_file_not_contains "$f" "$win"
  assert_file_contains "$f" "failed in <project>/a and in <project>\\b"
}

test_drive_letter_home_is_redacted_without_cygpath() {
  command -v cygpath >/dev/null 2>&1 && { skip_test "cygpath present"; return; }
  local proj; proj=$(_proj)
  HOME='D:\Users\me' _ki "$proj" add --kind error --title "win home" \
    --what 'failed in D:\Users\me\a, D:/Users/me/b and /d/Users/me/c' --expected e >/dev/null 2>&1
  assert_file_contains "$proj/.tlk/kit-issues.md" 'failed in ~\a, ~/b and ~/c'
}

# Issue #137: a bash whose $PWD has backslashes put the whole project path into the
# public issue body. A folder with backslashes in its name gives the same $PWD here.
test_body_names_the_kit_folder_not_its_absolute_path() {
  command -v cygpath >/dev/null 2>&1 && { skip_test "backslash is a separator here"; return; }
  local proj; proj=$(_proj)
  local kit='D:\Repo\_client_\talaka'
  mv "$proj/talaka" "$proj/$kit"
  ( cd "$proj" && bash "$kit/shared/feedback/tools/kit-issue.sh" add --kind error \
      --title t --what w --expected e ) >/dev/null 2>&1
  local out; out=$( cd "$proj" && bash "$kit/shared/feedback/tools/kit-issue.sh" show KI-001 2>&1 )
  assert_contains "$out" "kit (talaka/shared/feedback/tools/kit-issue.sh KI-001)"
  assert_not_contains "$out" "_client_"
}

test_evidence_file_lands_in_a_fenced_block() {
  local proj; proj=$(_proj)
  printf 'line one\nfailed at %s/src/a.sh\n' "$proj" > "$proj/err.log"
  _ki "$proj" add --kind error --title "crash" --what w --expected e \
    --evidence-file "$proj/err.log" >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_contains "$f" "~~~~text"
  assert_file_contains "$f" "failed at <project>/src/a.sh"
}

test_list_shows_pending_and_hides_dismissed() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  _add_slow "$proj" "second one" >/dev/null 2>&1
  _ki "$proj" dismiss KI-001 --reason "project hook, not the kit" >/dev/null 2>&1
  local out; out=$(_ki "$proj" list 2>&1)
  assert_not_contains "$out" "KI-001"
  assert_contains "$out" "KI-002"
  out=$(_ki "$proj" list --all 2>&1)
  assert_contains "$out" "KI-001  dismissed"
}

test_submit_without_confirm_previews_and_files_nothing() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  local out; out=$(_ki "$proj" submit KI-001 2>&1)
  assert_contains "$out" "[field report] log.sh takes 40s per write"
  assert_contains "$out" "What happened:** log.sh blocked for 41s"
  assert_contains "$out" "Preview only"
  assert_not_contains "$(cat "$proj/.gh-calls" 2>/dev/null)" "issue create" "preview never creates"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Status:** pending"
}

test_submit_confirm_files_and_records_the_url() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  _ki "$proj" submit KI-001 --confirm >/dev/null 2>&1
  assert_contains "$(cat "$proj/.gh-calls")" "issue create --repo bthos/talaka"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Status:** filed"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Issue:** https://github.com/bthos/talaka/issues/42"
}

test_submit_confirm_stops_on_similar_issues() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  local rc=0
  ( export GH_SIMILAR=$'8\tCLOSED\t[field report] log.sh takes ~10s per write on Git Bash / Windows\thttps://github.com/x/y/issues/8\n'
    _ki "$proj" submit KI-001 --confirm >/dev/null 2>&1 ) || rc=$?
  assert_eq "3" "$rc" "similar issue blocks filing"
  assert_not_contains "$(cat "$proj/.gh-calls")" "issue create"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Status:** pending"
}

test_body_omits_local_bookkeeping() {
  local proj; proj=$(_proj)
  _add_slow "$proj" >/dev/null 2>&1
  local out; out=$(_ki "$proj" show KI-001 2>&1)
  assert_not_contains "$out" "**Status:**"
  assert_not_contains "$out" "**Issue:**"
  assert_contains "$out" "**Kit version:**"
}

# Issue #29: the kit's own history of titles, as gh would return them.
_REMOTE=$'9\tCLOSED\t[field report] record-metrics.sh --since "$start" silently produces a garbage wall-ms when the shell variable does not survive across tool calls\thttps://github.com/bthos/talaka/issues/9\n12\tCLOSED\t[field report] check-coverage.sh writes a non-conforming handoff-log entry\thttps://github.com/bthos/talaka/issues/12\n3\tCLOSED\trecord-metrics.sh mkdir -p on unvalidated --feature path creates orphan dirs at CWD\thttps://github.com/bthos/talaka/issues/3\n'

test_submit_matches_a_closed_issue_in_other_words() {
  # #9 and #10 were the same bug in different words; the second was filed
  # because an exact-title search found nothing.
  local proj; proj=$(_proj)
  _ki "$proj" add --kind fabrication \
    --title "record-metrics.sh silently produces a bogus wall_ms when --since references a shell var" \
    --what w --expected e >/dev/null 2>&1
  local out rc=0
  out=$(GH_SIMILAR="$_REMOTE" _ki "$proj" submit KI-001 --confirm 2>&1) || rc=$?
  assert_eq "3" "$rc" "a closed look-alike blocks filing"
  assert_contains "$out" "#9 [CLOSED]"
  assert_not_contains "$out" "#3 [CLOSED]" "sharing only the file name is not similar"
  assert_not_contains "$out" "#12 [CLOSED]"
}

test_sync_links_an_entry_already_filed_verbatim() {
  local proj; proj=$(_proj)
  _ki "$proj" add --kind error --title "check-coverage.sh writes a non-conforming handoff-log entry" \
    --what w --expected e >/dev/null 2>&1
  GH_SIMILAR="$_REMOTE" _ki "$proj" sync >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/kit-issues-remote.tsv" "open and closed issues cached"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Status:** filed"
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Issue:** https://github.com/bthos/talaka/issues/12"
}

test_add_and_list_flag_likely_duplicates_from_the_cache() {
  local proj; proj=$(_proj)
  GH_SIMILAR="$_REMOTE" _ki "$proj" sync >/dev/null 2>&1
  local out
  out=$(_ki "$proj" add --kind error --title "check-coverage.sh handoff-log entry is non-conforming" \
          --what w --expected e 2>&1)
  assert_contains "$out" "looks like something already reported"
  assert_contains "$out" "#12 [CLOSED]"
  out=$(_ki "$proj" list 2>&1)
  assert_contains "$out" "≈ #12 [CLOSED]" "list marks the pending entry"
  assert_not_contains "$(cat "$proj/.gh-calls")" "issue create"
}

test_add_flags_a_local_entry_filed_in_other_words() {
  local proj; proj=$(_proj)
  _ki "$proj" add --kind error --title "defer.sh assigns a duplicate DD id after cross-reference entries" \
    --what w --expected e >/dev/null 2>&1
  _ki "$proj" link KI-001 https://github.com/bthos/talaka/issues/28 >/dev/null 2>&1
  local out
  out=$(_ki "$proj" add --kind error --title "defer.sh duplicate DD id numbering" --what w --expected e 2>&1)
  assert_contains "$out" "KI-001 [filed]"
  assert_file_contains "$proj/.tlk/kit-issues.md" "## KI-002:" "still recorded — a warning, not a veto"
}

# --- kind idea (issue #46) ---------------------------------------------------

_add_idea() {
  _ki "$1" add --kind idea --title "${2:-a side-task lane for small work}" \
    --problem "small fixes have no home outside a feature" \
    --proposal "a .tlk/side-tasks/ folder with its own log" "${@:3}"
}

test_idea_needs_problem_and_proposal_not_what_or_evidence() {
  local proj; proj=$(_proj)
  _add_idea "$proj" >/dev/null 2>&1 || fail "idea without --what/--expected/evidence was refused"
  local f="$proj/.tlk/kit-issues.md"
  assert_file_contains "$f" "- **Kind:** idea"
  assert_file_contains "$f" "- **Problem:** small fixes have no home outside a feature"
  assert_file_contains "$f" "- **Proposal:** a .tlk/side-tasks/ folder with its own log"
  assert_file_contains "$f" "- **Acceptance:** —"
  assert_file_not_contains "$f" "What happened"
  local rc=0; _ki "$proj" add --kind idea --title "no proposal" --problem p >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "an idea without --proposal is refused"
}

test_defect_kinds_keep_their_rules() {
  local proj rc; proj=$(_proj)
  rc=0; _ki "$proj" add --kind slow --title t --what w --expected e >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "slow still needs measured evidence"
  rc=0; _ki "$proj" add --kind error --title t --problem p --proposal s >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "error still needs --what and --expected"
}

test_idea_is_filed_as_an_idea() {
  local proj; proj=$(_proj)
  _add_idea "$proj" "a side-task lane for small work" --acceptance "a mid-feature bug gets its own folder" >/dev/null 2>&1
  local out; out=$(_ki "$proj" submit KI-001 2>&1)
  assert_contains "$out" "Title: [idea] a side-task lane for small work"
  assert_contains "$out" "<!-- Idea from an installed"
  assert_contains "$out" "**Acceptance:** a mid-feature bug gets its own folder"
  _ki "$proj" submit KI-001 --confirm >/dev/null 2>&1
  assert_contains "$(cat "$proj/.gh-calls")" "--title [idea] a side-task lane for small work"
}

test_sync_links_an_idea_filed_verbatim() {
  local proj; proj=$(_proj)
  _add_idea "$proj" >/dev/null 2>&1
  GH_SIMILAR=$'45\tOPEN\t[idea] a side-task lane for small work\thttps://github.com/bthos/talaka/issues/45\n' \
    _ki "$proj" sync >/dev/null 2>&1
  assert_file_contains "$proj/.tlk/kit-issues.md" "- **Issue:** https://github.com/bthos/talaka/issues/45"
}

test_long_idea_write_up_keeps_its_start_and_says_what_was_cut() {
  local proj i; proj=$(_proj)
  { printf 'PROBLEM STATEMENT\n'; for i in $(seq 1 250); do printf 'detail %d\n' "$i"; done; } > "$proj/idea.md"
  _add_idea "$proj" "long write-up" --evidence-file "$proj/idea.md" >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_contains "$f" "PROBLEM STATEMENT" "the start of a proposal is kept"
  assert_file_contains "$f" "[… 51 more line(s) of the file not included]"
}

test_long_log_keeps_its_end_and_says_what_was_cut() {
  local proj i; proj=$(_proj)
  for i in $(seq 1 100); do printf 'log %d\n' "$i"; done > "$proj/err.log"
  _ki "$proj" add --kind error --title "long log" --what w --expected e --evidence-file "$proj/err.log" >/dev/null 2>&1
  local f="$proj/.tlk/kit-issues.md"
  assert_file_contains "$f" "[first 40 line(s) of the file not included]"
  assert_file_contains "$f" "log 100"
  grep -qx "log 40" "$f" && fail "line 40 was in the cut part and must not be kept" || true
}

test_idea_and_field_report_prefixes_do_not_make_titles_similar() {
  local proj; proj=$(_proj)
  GH_SIMILAR=$'7\tOPEN\t[idea] dashboard for memory\thttps://x/7\n' _ki "$proj" sync >/dev/null 2>&1
  local out; out=$(_ki "$proj" add --kind error --title "promote.sh drops entities" --what w --expected e 2>&1)
  assert_not_contains "$out" "#7" "a shared [idea]/[field report] prefix is not a shared key word"
}

run_tests "$@"
