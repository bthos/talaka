#!/usr/bin/env bash
# Tests for templates/autoresearch/tools/record-metrics.sh — --feature resolution.
#
# The template is what run.sh --init installs; it is exercised here directly.
# Focus is the guard from issue #3: the script must never conjure a directory
# for an unresolvable --feature, because the row then lands somewhere nothing
# reads (Veles' fleet view silently undercounts that run).
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

METRICS="$KIT_ROOT/templates/autoresearch/tools/record-metrics.sh"

# A project with .tlk/features/<slug> present. Echoes the project root.
_proj_with_feature() {
  local slug="${1:-2026-08-10-club-invite-link}"
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/features/$slug"
  printf '%s' "$proj"
}

# _run PROJ ARGS... — run record-metrics from PROJ with ARTEFACTS_DIR pinned there.
_run() {
  local proj="$1"; shift
  ( cd "$proj" && ARTEFACTS_DIR="$proj/.tlk" bash "$METRICS" "$@" )
}

test_records_into_live_feature_dir() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature ".tlk/features/2026-08-10-club-invite-link" \
       --agent mokash --tokens 100 --wall-ms 1000 >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    "row landed in the live feature dir"
  assert_file_contains "$proj/.tlk/autoresearch/runs/cost.jsonl" '"agent":"mokash"' \
    "row also landed in the fleet-wide cost log"
}

test_bare_slug_resolves_under_features() {
  # The exact shape from the bug report: an unprefixed slug used to create
  # ./<slug>/metrics.jsonl at the CWD. It must resolve to .tlk/features/<slug>.
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature "2026-08-10-club-invite-link" \
       --agent mokash --tokens 100 --wall-ms 1000 >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    "bare slug auto-prefixed to .tlk/features/<slug>"
  assert_file_absent "$proj/2026-08-10-club-invite-link" \
    "no orphan directory created at the CWD"
}

test_bare_slug_resolves_under_archive() {
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/archive/features/2026-08-10-shipped"
  _run "$proj" --feature "2026-08-10-shipped" --agent zlydni >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/archive/features/2026-08-10-shipped/metrics.jsonl" \
    "bare slug found under .tlk/archive/features"
}

test_side_task_paths_resolve_live_archived_and_bare() {
  # A side-task is a --feature like any other (issue #45): live path, bare slug,
  # and a side-task already closed into .tlk/archive/side-tasks/.
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/side-tasks/2026-10-12-stale-test" "$proj/.tlk/archive/side-tasks/2026-10-11-done"
  _run "$proj" --feature ".tlk/side-tasks/2026-10-12-stale-test" --agent cmok >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/side-tasks/2026-10-12-stale-test/metrics.jsonl" "live side-task path"
  _run "$proj" --feature "2026-10-11-done" --agent zlydni >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/archive/side-tasks/2026-10-11-done/metrics.jsonl" "bare slug of a closed side-task"
  _run "$proj" --feature ".tlk/side-tasks/2026-10-11-done" --agent zlydni >/dev/null 2>&1
  assert_eq "2" "$(grep -c . "$proj/.tlk/archive/side-tasks/2026-10-11-done/metrics.jsonl")" \
    "closed between mark and record: the archived copy gets the row"
  assert_file_absent "$proj/.tlk/side-tasks/2026-10-11-done" "not resurrected"
}

test_bare_slug_resolves_under_audits() {
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/audits/2026-08-10-review"
  _run "$proj" --feature "2026-08-10-review" --agent yaga >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/audits/2026-08-10-review/metrics.jsonl" \
    "bare slug found under .tlk/audits"
}

test_archive_race_falls_back_to_archived_copy() {
  # Caller still holds the live path but zlydni already moved the folder.
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/archive/features/2026-08-10-moved"
  _run "$proj" --feature ".tlk/features/2026-08-10-moved" --agent zlydni >/dev/null 2>&1
  assert_file_exists "$proj/.tlk/archive/features/2026-08-10-moved/metrics.jsonl" \
    "row followed the feature into the archive"
  assert_file_absent "$proj/.tlk/features/2026-08-10-moved" \
    "archived feature not resurrected under .tlk/features"
}

test_unresolvable_feature_errors_without_creating_anything() {
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk"
  local out rc=0
  out=$(_run "$proj" --feature "2026-08-10-typo-slug" --agent mokash 2>&1) || rc=$?
  assert_ne "0" "$rc" "unresolvable --feature exits non-zero"
  assert_contains "$out" "does not resolve" "error names the failure"
  assert_file_absent "$proj/2026-08-10-typo-slug" "no orphan dir at the CWD"
  assert_file_absent "$proj/.tlk/features/2026-08-10-typo-slug" "no stub under .tlk/features"
}

test_unresolvable_feature_writes_no_row_anywhere() {
  # Refusing must be total: nothing in the fleet-wide cost log either, or the
  # run is counted with a path that does not exist.
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk"
  _run "$proj" --feature "./nowhere/at/all" --agent mokash >/dev/null 2>&1 || true
  assert_file_absent "$proj/nowhere" "nested bogus path not created"
  if [ -f "$proj/.tlk/autoresearch/runs/cost.jsonl" ]; then
    assert_file_not_contains "$proj/.tlk/autoresearch/runs/cost.jsonl" "nowhere" \
      "no cost row recorded for a refused feature"
  fi
}

test_confirmation_names_the_resolved_path() {
  local proj; proj=$(_proj_with_feature)
  local out
  out=$(_run "$proj" --feature "2026-08-10-club-invite-link" --agent mokash 2>&1)
  assert_contains "$out" ".tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    "confirmation reports where the row actually landed"
}

test_json_records_the_resolved_feature_path() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature "2026-08-10-club-invite-link" --agent mokash >/dev/null 2>&1
  assert_file_contains "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    '"feature":".tlk/features/2026-08-10-club-invite-link"' \
    "the row carries the resolved path, not the bare slug"
}

test_unnormalised_artefacts_dir_still_records_a_relative_path() {
  # "…//.tlk/" is what a TMPDIR or config ending in "/" produces; pwd never
  # prints that shape, so an unnormalised prefix match fell back to absolute.
  local proj; proj=$(_proj_with_feature)
  ( cd "$proj" && ARTEFACTS_DIR="${proj}//.tlk/" bash "$METRICS" \
      --feature "2026-08-10-club-invite-link" --agent mokash >/dev/null 2>&1 )
  assert_file_contains "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    '"feature":".tlk/features/2026-08-10-club-invite-link"' \
    "a doubled or trailing slash does not turn the row's path absolute"
}

# --- start time and wall-clock (issues #9, #10) ---------------------------
# Harnesses reset shell state between tool calls, so `start` captured in one
# call is empty in the next and `$(( ($(date +%s) - start) * 1000 ))` becomes
# "now in epoch ms". The start now lives in a file; explicit values are checked.

_row() { tail -n1 "$1/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl"; }

test_mark_start_writes_a_file_and_no_row() {
  local proj; proj=$(_proj_with_feature)
  local out; out=$(_run "$proj" --mark-start --agent cmok 2>/dev/null)
  assert_file_exists "$proj/.tlk/autoresearch/runs/.start-cmok" "mark written to a file"
  assert_eq "$(tr -d '[:space:]' < "$proj/.tlk/autoresearch/runs/.start-cmok")" "$out" \
    "mark holds the epoch it printed"
  assert_file_absent "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" \
    "--mark-start records no row"
}

test_record_reads_the_mark_and_derives_wall_ms() {
  local proj; proj=$(_proj_with_feature)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  local start=$(( $(date +%s) - 90 ))
  echo "$start" > "$proj/.tlk/autoresearch/runs/.start-cmok"
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok >/dev/null 2>&1
  local row wall; row=$(_row "$proj")
  wall=${row#*\"wall_ms\":}; wall=${wall%%,*}
  if [ "$wall" -lt 89000 ] || [ "$wall" -gt 95000 ]; then
    fail "wall_ms derived from the mark should be ~90000, got $wall"
  fi
  local mark; mark=$(cat "$proj/.tlk/autoresearch/runs/.start-cmok")
  case "$mark" in
    *" continued $start") ;;   # not "now - 90" again: a slow runner is seconds later by here
    *) fail "mark moves on to the row's end, keeping the run's start; got '$mark'" ;;
  esac
}

test_a_second_row_of_the_run_measures_from_the_first() {
  # Issue #85: one worker, two features. The first row used to remove the mark,
  # so the second had no start and recorded wall_ms null.
  local proj; proj=$(_proj_with_feature)
  mkdir -p "$proj/.tlk/features/2026-08-11-second" "$proj/.tlk/autoresearch/runs"
  echo $(( $(date +%s) - 90 )) > "$proj/.tlk/autoresearch/runs/.start-cmok"
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok >/dev/null 2>&1
  printf '%s continued %s\n' $(( $(date +%s) - 30 )) $(( $(date +%s) - 90 )) > "$proj/.tlk/autoresearch/runs/.start-cmok"
  local err; err=$(_run "$proj" --feature 2026-08-11-second --agent cmok 2>&1 >/dev/null)
  local row wall; row=$(tail -n1 "$proj/.tlk/features/2026-08-11-second/metrics.jsonl")
  wall=${row#*\"wall_ms\":}; wall=${wall%%,*}
  if [ "$wall" -lt 29000 ] || [ "$wall" -gt 35000 ]; then
    fail "the second row measures from the first row's end (~30000), got $wall"
  fi
  assert_contains "$err" "measuring from its previous row" "says it continued"
}

test_a_row_without_a_start_leaves_no_mark() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --tokens 5 >/dev/null 2>&1
  assert_file_absent "$proj/.tlk/autoresearch/runs/.start-cmok" "nothing to continue from"
}

test_mark_is_per_agent() {
  local proj; proj=$(_proj_with_feature)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  echo $(( $(date +%s) - 10 )) > "$proj/.tlk/autoresearch/runs/.start-bagnik"
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "cmok does not take bagnik's mark"
  assert_file_exists "$proj/.tlk/autoresearch/runs/.start-bagnik" "another agent's mark is left alone"
}

test_empty_since_from_a_lost_shell_variable_is_null() {
  # The exact field-report shape: start was empty, so wall-ms is now*1000.
  local proj; proj=$(_proj_with_feature)
  local start=""
  local err; err=$(_run "$proj" --feature 2026-08-10-club-invite-link --agent architecture-planning \
       --since "$start" --wall-ms $(( ($(date +%s) - start) * 1000 )) 2>&1 >/dev/null)
  assert_contains "$(_row "$proj")" '"wall_ms":null' "bogus wall_ms recorded as null, not as a number"
  assert_contains "$err" "not an epoch second" "empty --since is reported"
}

test_wall_ms_over_the_cap_is_null() {
  local proj; proj=$(_proj_with_feature)
  local err; err=$(_run "$proj" --feature 2026-08-10-club-invite-link --agent cmok \
       --wall-ms 1790005101000 2>&1 >/dev/null)
  assert_contains "$(_row "$proj")" '"wall_ms":null' "wall_ms > 24h recorded as null"
  assert_contains "$err" "exceeds" "the cap is named in the warning"
}

test_wall_ms_longer_than_since_is_null() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok \
       --since $(( $(date +%s) - 60 )) --wall-ms 3600000 >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "wall_ms beyond the elapsed time is null"
}

test_wall_ms_shorter_than_the_mark_is_the_time_since_the_mark() {
  # #142: a 151 s run was recorded as 35 s.
  local proj; proj=$(_proj_with_feature)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  echo $(( $(date +%s) - 151 )) > "$proj/.tlk/autoresearch/runs/.start-bagnik"
  local err wall
  err=$(_run "$proj" --feature 2026-08-10-club-invite-link --agent bagnik --wall-ms 35000 2>&1 >/dev/null)
  wall=$(_row "$proj" | sed -n 's/.*"wall_ms":\([0-9]*\).*/\1/p')
  if [ "${wall:-0}" -lt 151000 ]; then fail "wall_ms is the time since the mark, got '$wall'"; fi
  assert_contains "$err" "shorter than" "the replaced value is reported"
}

test_stale_or_future_since_is_ignored() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --since 0 >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "--since 0 gives no wall_ms"
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok \
       --since $(( $(date +%s) + 3600 )) >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "future --since gives no wall_ms"
}

test_plausible_wall_ms_is_kept() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --wall-ms 91500 >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":91500' "a real wall_ms is recorded as given"
}

test_non_numeric_wall_ms_is_null() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --wall-ms 1.5e3 >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "non-integer wall_ms never reaches the JSON raw"
}

test_agent_name_cannot_escape_the_runs_dir() {
  local proj; proj=$(_proj_with_feature)
  local rc=0
  _run "$proj" --mark-start --agent "../../x" >/dev/null 2>&1 || rc=$?
  assert_ne "0" "$rc" "path-like --agent rejected"
  assert_file_absent "$proj/.tlk/x" "nothing written outside runs/"
}

# --- TALAKA_ settings ------------------------------------------------------

test_max_run_seconds_setting_is_honoured() {
  local proj; proj=$(_proj_with_feature)
  ( cd "$proj" && TALAKA_METRICS_MAX_RUN=60 ARTEFACTS_DIR="$proj/.tlk" bash "$METRICS" \
      --feature 2026-08-10-club-invite-link --agent cmok --wall-ms 120000 ) >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"wall_ms":null' "a run over TALAKA_METRICS_MAX_RUN is null"
}

test_cost_per_token_setting_prices_an_estimated_row() {
  local proj; proj=$(_proj_with_feature)
  ( cd "$proj" && TALAKA_COST_PER_TOKEN=0.001 ARTEFACTS_DIR="$proj/.tlk" bash "$METRICS" \
      --feature 2026-08-10-club-invite-link --agent cmok --tokens 1000 ) >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"cost_usd":1.000000' "TALAKA_COST_PER_TOKEN applied"
}

test_pre_prefix_cost_name_still_works() {
  local proj; proj=$(_proj_with_feature)
  ( cd "$proj" && COST_PER_TOKEN=0.002 ARTEFACTS_DIR="$proj/.tlk" bash "$METRICS" \
      --feature 2026-08-10-club-invite-link --agent cmok --tokens 1000 ) >/dev/null 2>&1
  assert_contains "$(_row "$proj")" '"cost_usd":2.000000' "COST_PER_TOKEN fallback applied"
}

test_measured_row_records_provider_model_pairs() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent — nothing can be measured"; return; }
  local proj; proj=$(_proj_with_feature)
  local cfg="$proj/fakehome" now; now=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
  mkdir -p "$cfg/projects/p"
  printf '{"type":"assistant","cwd":"%s","isSidechain":false,"timestamp":"%s","message":{"model":"claude-opus-5","usage":{"input_tokens":100,"output_tokens":200,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0}}}}\n' \
    "$(cd "$proj" && pwd)" "$now" > "$cfg/projects/p/s.jsonl"
  ( unset PI_SESSION_FILE TLK_HARNESS CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY ANTHROPIC_BASE_URL
    CLAUDE_CONFIG_DIR="$cfg" _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --since $(( $(date +%s) - 60 )) ) >/dev/null 2>&1
  local row; row=$(tail -n1 "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl")
  assert_eq "measured" "$(printf '%s' "$row" | jq -r '.source')" "the row is measured"
  assert_eq "anthropic/claude-opus-5/300" "$(printf '%s' "$row" | jq -r '.models[0] | "\(.provider)/\(.model)/\(.tokens)"')" "it names the provider/model pair and its tokens"
}

test_estimated_row_has_no_model_split() {
  local proj; proj=$(_proj_with_feature)
  _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok --tokens 500 >/dev/null 2>&1
  assert_file_contains "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl" '"source":"estimated","models":null' \
    "a guessed row never claims a model"
}

# _measured_run PROJ USED5_START USED5_END RESET5_START RESET5_END → the row
_measured_run() {
  local proj="$1" cfg="$1/fakehome" now; now=$(date +%s)
  mkdir -p "$cfg/projects/p" "$proj/.tlk/autoresearch/runs"
  printf 'captured_at=%s\nused_5h=%s\nresets_5h=%s\nused_7d=20\nresets_7d=%s\nused_spend=-1\n' "$now" "$2" "$4" "$(( now + 500000 ))" > "$proj/.tlk/usage.env"
  ( unset PI_SESSION_FILE TLK_HARNESS; CLAUDE_CONFIG_DIR="$cfg" _run "$proj" --mark-start --agent cmok ) >/dev/null 2>&1
  printf '{"type":"assistant","cwd":"%s","isSidechain":false,"timestamp":"%s","message":{"model":"claude-opus-5","usage":{"input_tokens":100,"output_tokens":200,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0}}}}\n' \
    "$(cd "$proj" && pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" > "$cfg/projects/p/s.jsonl"
  printf 'captured_at=%s\nused_5h=%s\nresets_5h=%s\nused_7d=21\nresets_7d=%s\nused_spend=-1\n' "$now" "$3" "$5" "$(( now + 500000 ))" > "$proj/.tlk/usage.env"
  ( unset PI_SESSION_FILE TLK_HARNESS CLAUDE_CODE_USE_BEDROCK ANTHROPIC_BASE_URL
    CLAUDE_CONFIG_DIR="$cfg" _run "$proj" --feature 2026-08-10-club-invite-link --agent cmok ) >/dev/null 2>&1
  tail -n1 "$proj/.tlk/features/2026-08-10-club-invite-link/metrics.jsonl"
}

test_measured_row_records_the_limit_points_it_took() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  local proj; proj=$(_proj_with_feature)
  local r=$(( $(date +%s) + 9000 ))
  local row; row=$(_measured_run "$proj" 10 14 "$r" "$r")
  assert_eq '{"5h":[10,14],"7d":[20,21]}' "$(printf '%s' "$row" | jq -c '.limits')" "start and end used % per window"
  assert_eq "300" "$(printf '%s' "$row" | jq -r '.models[0].input + .models[0].output')" "per-kind tokens kept for re-pricing"
  assert_file_contains "$proj/.tlk/autoresearch/runs/.start-cmok.usage" "used_5h=14" "the saved snapshot moves on with the mark"
}

test_a_window_that_reset_mid_run_is_not_recorded() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  local proj; proj=$(_proj_with_feature)
  local r=$(( $(date +%s) + 9000 ))
  local row; row=$(_measured_run "$proj" 80 3 "$r" "$(( r + 18000 ))")
  assert_eq '{"7d":[20,21]}' "$(printf '%s' "$row" | jq -c '.limits')" "the 5h window reset, so only 7d is kept"
}

test_every_work_folder_and_its_archive_resolve() {
  local proj r; proj=$(make_tmp_project)
  for r in features side-tasks goals debug audits maps research; do
    mkdir -p "$proj/.tlk/$r/2026-08-10-live-$r" "$proj/.tlk/archive/$r/2026-08-10-old-$r"
    _run "$proj" --feature "2026-08-10-live-$r" --agent cmok >/dev/null 2>&1 || fail "$r: slug not resolved"
    assert_file_exists "$proj/.tlk/$r/2026-08-10-live-$r/metrics.jsonl" "$r: bare slug"
    _run "$proj" --feature ".tlk/$r/2026-08-10-old-$r" --agent cmok >/dev/null 2>&1 || fail "$r: archived path not resolved"
    assert_file_exists "$proj/.tlk/archive/$r/2026-08-10-old-$r/metrics.jsonl" "$r: live path of an archived folder"
  done
}

run_tests "$@"
