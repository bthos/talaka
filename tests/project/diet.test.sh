#!/usr/bin/env bash
# diet.sh (#99): skills and agents that never ran in the window, and curated
# memory entries no search returned. Reports only; removes nothing.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/shared/project/tools/diet.sh"

# A project with features, two skills, two agents and two curated entries.
_proj() {
  local p; p=$(make_tmp_project)
  mkdir -p "$p/.tlk/features/2026-11-01-a" "$p/.tlk/archive/features/2026-10-01-b" \
           "$p/.tlk/archive/features/2026-01-01-old" "$p/.tlk/memory" "$p/.tlk/autoresearch/runs" \
           "$p/.claude/skills/metered" "$p/.claude/skills/quiet" "$p/.claude/agents"
  echo 'Calls record-metrics.sh before returning.' > "$p/.claude/skills/metered/SKILL.md"
  echo 'Records nothing.' > "$p/.claude/skills/quiet/SKILL.md"
  echo 'Calls record-metrics.sh.' > "$p/.claude/agents/cmok.md"
  echo 'Calls record-metrics.sh.' > "$p/.claude/agents/yaga.md"
  printf '%s\n' '{"ts":"2026-11-02T10:00:00Z","agent":"cmok"}' \
                '{"ts":"2025-12-01T10:00:00Z","agent":"metered"}' > "$p/.tlk/autoresearch/runs/cost.jsonl"
  cat > "$p/.tlk/memory/decisions.md" <<'EOM'
# Decisions

- id: mem_aaaa1111
  decided: 2026-04-30
  text: |
    Use Postgres for the main store.

- id: mem_bbbb2222
  decided: 2026-05-01
  text: Every API handler validates its input.
EOM
  printf '2026-11-03T00:00:00Z\tmem_aaaa1111\n2025-01-01T00:00:00Z\tmem_bbbb2222\n' > "$p/.tlk/memory/search-hits.tsv"
  printf '%s' "$p"
}
_diet() { local p="$1"; shift; ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$TOOL" "$@" ); }

test_the_window_is_the_last_n_features() {
  local p; p=$(_proj)
  local out; out=$(_diet "$p" --features 2 --no-transcripts)
  assert_contains "$out" "the last 2 feature(s), since 2026-10-01" "window starts at the oldest of the last two"
  assert_contains "$out" "skill  metered" "a run before the window does not count"
  assert_not_contains "$out" "agent  cmok" "a run in the window counts"
}

test_without_transcripts_an_unmetered_skill_is_unknown_not_unused() {
  local p; p=$(_proj)
  local out; out=$(_diet "$p" --features 2 --no-transcripts)
  assert_contains "$out" "Unknown — 1" "one skill cannot be judged"
  assert_contains "$(printf '%s' "$out" | sed -n '/^Unknown/,/^$/p')" "skill  quiet"
  assert_contains "$(printf '%s' "$out" | sed -n '/^Never invoked/,/^$/p')" "agent  yaga" "a metered agent with no row is unused"
}

test_transcripts_count_skill_calls_subagents_and_slash_commands() {
  local p; p=$(_proj)
  mkdir -p "$p/tr/sub"
  printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"plug:quiet"}}]}}' > "$p/tr/s.jsonl"
  printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Agent","input":{"subagent_type":"yaga"}}]}}' > "$p/tr/sub/a.jsonl"
  printf '%s\n' '{"type":"user","message":{"content":"<command-name>/metered</command-name>"}}' > "$p/tr/c.jsonl"
  local out; out=$(_diet "$p" --features 2 --transcripts "$p/tr" --json)
  if command -v jq >/dev/null 2>&1; then
    assert_eq "0 3" "$(printf '%s' "$out" | jq -r '"\(.unused | length) \(.evidence.transcripts)"')" "every installed part ran"
  else
    assert_contains "$out" '"unused":[]' "every installed part ran"
  fi
}

test_names_curated_entries_no_search_returned_in_the_window() {
  local p; p=$(_proj)
  local out; out=$(_diet "$p" --features 2 --no-transcripts)
  assert_contains "$out" "no search returned — 1 of 2"
  assert_contains "$out" "mem_bbbb2222" "returned only before the window"
  assert_not_contains "$out" "mem_aaaa1111  " "returned in the window"
  assert_contains "$out" "Every API handler validates" "inline text: form is read"
}

test_no_searches_logged_says_so_instead_of_listing_everything() {
  local p; p=$(_proj)
  rm "$p/.tlk/memory/search-hits.tsv"
  local out; out=$(_diet "$p" --no-transcripts)
  assert_contains "$out" "no searches logged"
  assert_not_contains "$out" "mem_aaaa1111"
}

test_json_is_valid() {
  local p; p=$(_proj)
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  _diet "$p" --no-transcripts --json | jq -e '.memory.curated == 2 and .window.features == 3' >/dev/null \
    || fail "json did not parse or lacks fields"
}

test_bad_features_value_is_usage_error() {
  local p; p=$(_proj); local rc=0
  _diet "$p" --features x >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc"
}

run_tests "$@"
