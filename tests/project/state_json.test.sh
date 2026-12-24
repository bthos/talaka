#!/usr/bin/env bash
# feature-status.sh --json (#109): the state --watch shows, for the kit's tools.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

FS="$KIT_ROOT/shared/project/tools/feature-status.sh"
_json() { ( cd "${1%/.tlk}" && ARTEFACTS_DIR="$1" bash "$FS" --json ); }

_project() {
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art/features/2026-11-01-billing" "$art/side-tasks/2026-11-02-typo" "$art/autoresearch/runs"
  cat > "$art/features/2026-11-01-billing/handoff-log.md" <<'LOG'
## 2026-11-01 14:00 Bagnik → Coordinator [test gate] done
Result: PASS
Recommend: @cmok
## 2026-11-01 15:00 Cmok [build] progress
Result: the "export" API, C:\temp
LOG
  cat > "$art/side-tasks/2026-11-02-typo/handoff-log.md" <<'LOG'
## 2026-11-02 10:00 Cmok → Coordinator [side-task] done
Result: fixed
Recommend: STOP — confirm the wording
LOG
  touch -t 202601010000 "$art/side-tasks/2026-11-02-typo/handoff-log.md"
  printf '{"source":"measured","tokens":412000,"cost_usd":1.25}\n{"source":"estimated","tokens":9,"cost_usd":9}\n' \
    > "$art/features/2026-11-01-billing/metrics.jsonl"
  { printf '{"ts":"%s","source":"measured","tokens":100,"cost_usd":0.5}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '{"ts":"2020-01-01T00:00:00Z","source":"measured","tokens":7,"cost_usd":7}\n'; } > "$art/autoresearch/runs/cost.jsonl"
  printf '%s' "$art"
}

test_nothing_in_flight_is_still_json() {
  local art; art="$(make_tmp_project)/.tlk"; mkdir -p "$art"
  local out; out=$(_json "$art")
  assert_contains "$out" '{"current":null,"waiting":0,"spend_today":null,'
  assert_contains "$out" '"items":[]}'
}

test_the_state_without_a_json_parser() {
  local out; out=$(_json "$(_project)")
  assert_contains "$out" '"current":"features/2026-11-01-billing","waiting":1,"spend_today":{"usd":0.5000,"tokens":100}' "today only"
  assert_contains "$out" '"item":"features/2026-11-01-billing","stage":"build","state":"working","who":"cmok","since":"2026-11-01 15:00","text":"the \"export\" API, C:\\temp","next":null'
  assert_contains "$out" '"spend":{"usd":1.2500,"tokens":412000}' "an estimated row is not spend"
  assert_contains "$out" '"state":"waiting","who":"Cmok","since":"2026-11-02 10:00","text":"STOP — confirm the wording"'
}

test_it_parses() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  assert_eq "2 working waiting" "$(_json "$(_project)" | jq -r '"\(.items | length) \(.items | map(.state) | join(" "))"')"
}

run_tests "$@"
