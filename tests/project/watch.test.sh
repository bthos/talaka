#!/usr/bin/env bash
# feature-status.sh --watch — the live view of the work in flight (#102). Off a
# terminal (as here) it prints one frame and exits, which is what these test.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

FS="$KIT_ROOT/shared/project/tools/feature-status.sh"
_fs() { local art="$1"; shift; ( cd "${art%/.tlk}" && ARTEFACTS_DIR="$art" bash "$FS" "$@" ); }
_log() {  # _log ART DIR — reads the log body from stdin
  mkdir -p "$1/$2"; cat > "$1/$2/handoff-log.md"
}

test_nothing_in_flight() {
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art"
  assert_contains "$(_fs "$art" --watch)" "Nothing in flight"
}

test_the_most_recent_log_is_shown_with_its_worker_and_spend() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-01-billing <<'LOG'
## 2026-11-01 13:00 architecture-planning → Coordinator [arch + tests] done
Result: plan and 12 red tests
Recommend: @bagnik
## 2026-11-01 14:00 Bagnik → Coordinator [test gate] done
Result: PASS — 12 red, as expected
Recommend: @cmok
## 2026-11-01 15:00 Cmok [build] progress
Result: started — the export API
LOG
  printf '{"source":"measured","tokens":412000,"cost_usd":1.25}\n{"source":"estimated","tokens":9,"cost_usd":9}\n' \
    > "$art/features/2026-11-01-billing/metrics.jsonl"
  _log "$art" side-tasks/2026-11-02-typo <<'LOG'
## 2026-11-02 10:00 Cmok → Coordinator [side-task] done
Result: fixed
Recommend: STOP — confirm the wording
LOG
  touch -t 202601010000 "$art/side-tasks/2026-11-02-typo/handoff-log.md"
  local out; out=$(_fs "$art" --watch)
  assert_contains "$out" "▶ features/2026-11-01-billing   stage: build" "the newest log, at the stage of its last entry"
  assert_contains "$out" "● cmok is working" "a progress entry last: someone is at work"
  assert_contains "$out" "[build] — started — the export API"
  assert_contains "$out" 'spend: $1.25 measured · 412k tokens · 1 row(s) not measured' "an estimated row is not spend"
  assert_contains "$out" "bagnik → [test gate] pass — PASS" "latest entries, newest first"
  assert_contains "$out" "side-tasks/2026-11-02-typo" "other work in flight"
  assert_contains "$out" "■ waits for you" "and whether it waits for the user"
  # The header ends in the clock (HH:MM:SS), which can tick between the two
  # runs: compare the header without it, and every line after it.
  local once; once=$(_fs "$art" --watch --once)
  local head=${out%%$'\n'*} once_head=${once%%$'\n'*}
  assert_eq "${head% · *}" "${once_head% · *}" "--once: the same header, clock aside"
  assert_eq "${out#*$'\n'}" "${once#*$'\n'}" "--once is the same single frame"
}

test_a_stop_and_a_return_read_differently() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-03-login <<'LOG'
## 2026-11-03 10:00 mockups-creating → Coordinator [mockups] done
Recommend: STOP — user UAT required
Why: mockups are unapproved
LOG
  assert_contains "$(_fs "$art" --watch)" "■ waits for you (since 2026-11-03 10:00, mockups-creating): STOP — user UAT required"
  printf '## 2026-11-03 11:00 [User] → Coordinator [UAT] pass\nRecommend: /architecture-planning\n' \
    >> "$art/features/2026-11-03-login/handoff-log.md"
  assert_contains "$(_fs "$art" --watch)" "○ user returned [uat] pass — the coordinator routes next: /architecture-planning"
}

test_bad_interval_is_refused() {
  local art; art="$(make_tmp_project)/.tlk"
  local rc=0; _fs "$art" --watch --interval 0 >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc"
  rc=0; _fs "$art" --watch --bogus >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc"
}

test_worker_names_are_coloured_only_when_asked_or_on_a_terminal() {
  local art out esc=$'\033'; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-03-login <<'LOG'
## 2026-11-03 09:00 architecture-planning → Coordinator [arch + tests] done
Result: plan
## 2026-11-03 10:00 [Cmok] → Coordinator [build] done
Result: built
Recommend: @bagnik
LOG
  assert_not_contains "$(_fs "$art")$(_fs "$art" --watch)" "$esc" "plain when piped"
  assert_contains "$(CLICOLOR_FORCE=1 _fs "$art")" "10:00 ${esc}[38;5;167m[Cmok]${esc}[0m → Coordinator"
  out=$(CLICOLOR_FORCE=1 _fs "$art" --watch)
  assert_contains "$out" "○ ${esc}[38;5;167mcmok${esc}[0m returned"
  assert_contains "$out" "${esc}[38;5;32marchitecture-planning${esc}[0m → [" "a skill, in the skills' colour"
}

run_tests "$@"
