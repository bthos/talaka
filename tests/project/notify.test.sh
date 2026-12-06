#!/usr/bin/env bash
# shared/notify/tools/notify.sh — a STOP becomes one notification, through a
# channel the user chose (issue #108). Tests use TALAKA_NOTIFY_CMD with a fake
# that records its arguments; no desktop, no network.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

NOTIFY="$KIT_ROOT/shared/notify/tools/notify.sh"

_setup() {  # echoes ART; the fake command appends "title|message|link" to ART/sent
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art/features/2026-11-01-export" "$art/dashboard"
  : > "$art/dashboard/index.html"
  cat > "$art/fake-notify.sh" <<'FAKE'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$(dirname "$0")/sent"
FAKE
  cat > "$art/features/2026-11-01-export/handoff-log.md" <<'LOG'
## 2026-11-01 10:00 mockups-creating → Coordinator [mockups] done
Result: mockups complete
Recommend: STOP — user UAT required before architecture-planning.
LOG
  printf '%s' "$art"
}

_run() { local art="$1"; shift; ARTEFACTS_DIR="$art" TALAKA_NOTIFY="${MODE:-desktop}" TALAKA_NOTIFY_CMD="bash $art/fake-notify.sh" bash "$NOTIFY" "$@"; }

test_a_stop_is_notified_once_with_reason_and_link() {
  local art; art=$(_setup)
  _run "$art" run
  _run "$art" run
  assert_eq "1" "$(wc -l < "$art/sent" | tr -d ' ')" "one notification for one stop, however often the hook fires"
  local sent; sent=$(cat "$art/sent")
  assert_contains "$sent" "Talaka: 2026-11-01-export waits for you|mockups-creating: user UAT required before architecture-planning." "title and reason"
  assert_contains "$sent" "index.html#item/features/2026-11-01-export" "a deep link into the dashboard"
}

test_a_stop_that_clears_and_returns_is_new() {
  local art; art=$(_setup)
  local log="$art/features/2026-11-01-export/handoff-log.md"
  _run "$art" run
  printf '## 2026-11-01 11:00 [User] → Coordinator [UAT] fail\nResult: rejected\nRecommend: /mockups-creating\n' >> "$log"
  _run "$art" run
  printf '## 2026-11-01 12:00 mockups-creating → Coordinator [mockups] done\nResult: round 2\nRecommend: STOP — user UAT required\n' >> "$log"
  _run "$art" run
  assert_eq "2" "$(wc -l < "$art/sent" | tr -d ' ')" "the second round's stop is notified too"
}

test_off_by_default_sends_nothing() {
  local art; art=$(_setup)
  ARTEFACTS_DIR="$art" TALAKA_NOTIFY_CMD="bash $art/fake-notify.sh" bash "$NOTIFY" run
  assert_file_absent "$art/sent" "TALAKA_NOTIFY unset is off"
  assert_file_absent "$art/.notified" "and keeps no state"
  local rc=0; ARTEFACTS_DIR="$art" bash "$NOTIFY" test >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "test refuses while off"
}

test_tick_hook_sends_it() {
  local art; art=$(_setup)
  ARTEFACTS_DIR="$art" TALAKA_NOTIFY=desktop TALAKA_NOTIFY_CMD="bash $art/fake-notify.sh" \
    bash "$KIT_ROOT/memory/tools/tick.sh" >/dev/null 2>&1
  assert_file_exists "$art/sent" "the memory Stop hook runs notify"
}

run_tests "$@"
