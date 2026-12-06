#!/usr/bin/env bash
# memory/tools/why.sh — a decision's history from curated memory (supersedes
# chains) and the archived handoff-logs (issue #100). Read-only.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

WHY="$KIT_ROOT/memory/tools/why.sh"

_art() {
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art/memory" "$art/archive/features/2026-11-03-sessions"
  cat > "$art/memory/decisions.md" <<'MEM'
# decisions

- id: mem_aaaa1111
  decided: 2026-09-12
  entity_type: decision
  entities: [auth, src/session.ts]
  confidence: medium
  source: archive/features/2026-09-12-login/LESSONS.md
  text: |
    Sessions are JWTs kept in localStorage.    [superseded by mem_bbbb2222]

- id: mem_bbbb2222
  decided: 2026-11-03
  entity_type: decision
  entities: [auth, src/session.ts]
  confidence: high
  supersedes: mem_aaaa1111
  source: archive/features/2026-11-03-sessions/LESSONS.md
  text: |
    Sessions live server-side in Redis;
    the cookie holds only an opaque id.

- id: mem_cccc3333
  decided: 2026-10-01
  entity_type: pattern
  entities: [csv]
  confidence: medium
  text: Export files are streamed, never buffered.
MEM
  printf '# system\n' > "$art/memory/system.md"
  cat > "$art/archive/features/2026-11-03-sessions/handoff-log.md" <<'LOG'
## 2026-11-03 10:00 [Bagnik] → Coordinator [code QA] pass
Result: PASS — session store moved to Redis
Why: localStorage JWTs leaked on XSS; Redis sessions can be revoked
LOG
  printf '%s' "$art"
}

_why() { local art="$1"; shift; ARTEFACTS_DIR="$art" bash "$WHY" "$@"; }

test_shows_the_whole_chain_newest_first() {
  local art; art=$(_art)
  local out; out=$(_why "$art" auth --logs 0)
  assert_contains "$out" 'Decisions about "auth" — 1 in memory' "one chain, not two entries"
  local newer older
  newer=$(printf '%s\n' "$out" | grep -n 'mem_bbbb2222' | head -1 | cut -d: -f1)
  older=$(printf '%s\n' "$out" | grep -n 'mem_aaaa1111' | head -1 | cut -d: -f1)
  [ "${newer:-99}" -lt "${older:-0}" ] || _fail_line "the current decision comes before the one it replaced"
  assert_contains "$out" "Sessions live server-side in Redis; the cookie holds only an opaque id." "multi-line text joined"
  assert_contains "$out" "[superseded]" "the old one is marked"
  assert_not_contains "$out" "[superseded by" "without the raw tag"
  assert_contains "$out" "from archive/features/2026-11-03-sessions/LESSONS.md" "and where each came from"
}

test_finds_by_file_id_and_logs() {
  local art; art=$(_art)
  assert_contains "$(_why "$art" src/session.ts --logs 0)" "mem_bbbb2222" "by file path"
  assert_contains "$(_why "$art" mem_aaaa1111 --logs 0)" "mem_bbbb2222" "an old id leads to the current one"
  local out; out=$(_why "$art" redis)
  assert_contains "$out" "In archived handoff-logs:" "log lines too"
  assert_contains "$out" "2026-11-03-sessions  Why: localStorage JWTs leaked" "with the feature they came from"
}

test_nothing_recorded_is_exit_1_and_no_args_lists_changes() {
  local art; art=$(_art)
  local rc=0; _why "$art" kubernetes >/dev/null || rc=$?
  assert_eq "1" "$rc" "nothing found"
  local out; out=$(_why "$art")
  assert_contains "$out" "Recent changes of mind" "no argument: the latest supersessions"
  assert_contains "$out" "mem_bbbb2222" "with the new decision"
}

run_tests "$@"
