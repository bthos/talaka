#!/usr/bin/env bash
# feature-status.sh --waiting — what waits for the user. The same rule as the
# dashboard's Today view: the last routing event (a return entry, or a note the
# coordinator wrote itself) is a STOP. Progress entries do not count.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

FS="$KIT_ROOT/shared/project/tools/feature-status.sh"
_fs() { local art="$1"; shift; ARTEFACTS_DIR="$art" bash "$FS" "$@"; }

_log() {  # _log ART DIR — reads the log body from stdin
  mkdir -p "$1/$2"; cat > "$1/$2/handoff-log.md"
}

test_a_stop_return_waits_until_the_next_routing_event() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-01-export <<'LOG'
## 2026-11-01 10:00 mockups-creating → Coordinator [mockups] done
Result: mockups complete
Recommend: STOP — user UAT required before architecture-planning.
Why: mockups are unapproved
## 2026-11-01 10:05 Mokash [docs] progress
Result: drafting the guide
LOG
  local out; out=$(_fs "$art" --waiting --tsv)
  assert_eq $'features/2026-11-01-export\t2026-11-01 10:00\tmockups-creating\tSTOP — user UAT required before architecture-planning. — mockups are unapproved' \
    "$out" "a progress entry after it does not clear the stop"
  printf '## 2026-11-01 11:00 [User] → Coordinator [UAT] pass\nResult: accepted\nRecommend: /architecture-planning\n' \
    >> "$art/features/2026-11-01-export/handoff-log.md"
  assert_eq "" "$(_fs "$art" --waiting --tsv)" "the next return clears it"
  assert_eq "Nothing waits for you." "$(_fs "$art" --waiting)" "and says so in words"
}

test_a_coordinator_stop_note_waits_too() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" side-tasks/2026-11-02-flaky <<'LOG'
## 2026-11-02 09:00 Bagnik → Coordinator [code QA] fail
Result: FAIL — 3 tests
Recommend: @cmok
## 2026-11-02 09:30 [Coordinator] STOP — three fix cycles, no change in the failure
LOG
  assert_contains "$(_fs "$art" --waiting)" "■ 2026-11-02-flaky waits for you (since 2026-11-02 09:30, Coordinator): STOP — three fix cycles" \
    "a stop the coordinator decided itself"
  _log "$art" features/2026-11-03-pace <<'LOG'
## 2026-11-03 09:00 [Coordinator] pace normal → slow-down
LOG
  assert_not_contains "$(_fs "$art" --waiting --tsv)" "2026-11-03-pace" "other coordinator notes are not stops"
}

test_research_waits_and_a_design_needs_no_spec() {
  local proj art out; proj=$(make_tmp_project); art="$proj/.tlk"
  mkdir -p "$art/research/2026-11-01-pager" "$art/features/2026-11-02-adapt-wiki" "$art/features/2026-11-03-plain"
  printf '## 2026-11-01 10:00 research-briefing → Coordinator [research] done\nRecommend: STOP — pick an approach\n' \
    > "$art/research/2026-11-01-pager/handoff-log.md"
  : > "$art/features/2026-11-02-adapt-wiki/adaptation.md"
  out=$(ARTEFACTS_DIR="$art" bash "$KIT_ROOT/shared/project/tools/feature-status.sh" --waiting)
  assert_contains "$out" "2026-11-01-pager waits for you" "research that stops is listed"
  out=$(ARTEFACTS_DIR="$art" bash "$KIT_ROOT/shared/project/tools/feature-status.sh")
  assert_not_contains "$out" "2026-11-01-pager" "research is not a feature"
  assert_contains "$out" "Next: /architecture-planning" "an adaptation goes to planning"
  assert_contains "$out" "Next: /requirements-eliciting" "a folder with nothing still needs a spec"
}

run_tests "$@"
