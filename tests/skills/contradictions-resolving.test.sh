#!/usr/bin/env bash
# contradictions-resolving (TRIZ) — new-session.sh bootstrap, run-evals.sh runner,
# and the shape of the shipped references and evals.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

SKILL="$KIT_ROOT/skills/contradictions-resolving"

# --- new-session.sh ------------------------------------------------------------

test_new_session_requires_slug() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  if ( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh ) >/dev/null 2>&1; then
    fail "new-session.sh should fail without a slug"
  fi
}

test_new_session_rejects_a_slug_that_is_a_path() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  if ( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh ../evil ) >/dev/null 2>&1; then
    fail "new-session.sh should refuse a slug with path characters"
  fi
}

test_standalone_creates_its_own_folder() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  local out
  out=$( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh cache-freshness )

  local dir="$proj/.tlk/features/$(date +%Y-%m-%d)-triz-cache-freshness"
  assert_file_exists "$dir/triz-cache-freshness.md"
  assert_file_exists "$dir/handoff-log.md"
  assert_file_not_contains "$dir/triz-cache-freshness.md" "{{SLUG}}" "worksheet has SLUG rendered"
  assert_file_not_contains "$dir/handoff-log.md" "{{TRIZ_ID}}" "handoff log has TRIZ_ID rendered"
  assert_file_contains "$dir/triz-cache-freshness.md" "Physical contradiction" "worksheet carries the PC step"
  assert_file_contains "$dir/triz-cache-freshness.md" "Compromises set aside" "worksheet carries the compromise list"
  assert_contains "$out" "MODE=standalone" "reports standalone mode"
  assert_contains "$out" "WORKSHEET=.tlk/features/$(date +%Y-%m-%d)-triz-cache-freshness/triz-cache-freshness.md" \
    "prints machine-readable WORKSHEET"
}

test_side_loop_writes_into_the_feature_without_a_handoff_log() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  local feat="$proj/.tlk/features/2026-12-01-billing"
  mkdir -p "$feat"
  echo "ORIGINAL LOG" > "$feat/handoff-log.md"

  local out
  out=$( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh retries .tlk/features/2026-12-01-billing/ )
  assert_file_exists "$feat/triz-retries.md"
  assert_file_contains "$feat/handoff-log.md" "ORIGINAL LOG" "the feature's own handoff log is untouched"
  assert_contains "$out" "MODE=side-loop" "reports side-loop mode"
  assert_contains "$out" "FEATURE_PATH=.tlk/features/2026-12-01-billing" "trailing slash dropped from the path"
  [ -d "$proj/.tlk/features/$(date +%Y-%m-%d)-triz-retries" ] \
    && fail "side-loop mode must not create a folder of its own"
  return 0
}

test_side_loop_refuses_a_missing_feature() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  if ( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh x .tlk/features/nope ) >/dev/null 2>&1; then
    fail "new-session.sh should fail for a feature folder that does not exist"
  fi
}

test_new_session_never_overwrites() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  ( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh cache-freshness ) >/dev/null
  local sheet="$proj/.tlk/features/$(date +%Y-%m-%d)-triz-cache-freshness/triz-cache-freshness.md"
  echo "USER-EDIT" >> "$sheet"

  local out
  out=$( cd "$proj" && bash talaka/skills/contradictions-resolving/new-session.sh cache-freshness )
  assert_contains "$out" "already exists" "second run says so"
  assert_file_contains "$sheet" "USER-EDIT" "re-run preserves edits"
}

# --- run-evals.sh --------------------------------------------------------------

# A project whose generator echoes the task and whose judge passes only answers
# that carry the given text. Echoes the project root.
_eval_project() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  mkdir -p "$proj/.tlk"
  cat > "$proj/gen.sh" <<'SH'
#!/usr/bin/env bash
p=$(cat)
case "$p" in *moment.js*) echo "No contradiction here." ;; *) echo "PC: X must be P and not-P." ;; esac
SH
  make_fake_judge "$proj/judge.sh" "$1"
  printf -- '- **Judge command:** `bash %s`\n- **Generator command:** `bash %s`\n' \
    "$proj/judge.sh" "$proj/gen.sh" > "$proj/.tlk/PROJECT.md"
  printf '%s' "$proj"
}

test_run_evals_scores_every_case() {
  local proj; proj=$(_eval_project "PC: X must be P")
  local out rc=0
  out=$( cd "$proj" && bash talaka/skills/contradictions-resolving/run-evals.sh --no-cache 2>&1 ) || rc=$?
  local n; n=$(find "$SKILL/evals" -name '*.md' ! -name README.md | wc -l | tr -d ' ')
  local want=$((n - 1))
  assert_contains "$out" "[0] no-contradiction" "the stop-rule case fails a judge that wants a PC"
  assert_contains "$out" "[1] verbose-logs" "a case whose answer satisfies the judge passes"
  assert_contains "$out" "SCORE=$want/$n" "score counts every case"
  assert_eq 1 "$rc" "exit 1 when any case fails"
}

test_run_evals_runs_named_cases_only() {
  local proj; proj=$(_eval_project "No contradiction")
  local out rc=0
  out=$( cd "$proj" && bash talaka/skills/contradictions-resolving/run-evals.sh --no-cache no-contradiction ) || rc=$?
  assert_contains "$out" "[1] no-contradiction" "named case runs"
  assert_contains "$out" "SCORE=1/1" "only the named case is scored"
  assert_eq 0 "$rc" "exit 0 when every case passes"
}

test_run_evals_rejects_an_unknown_case() {
  local proj; proj=$(_eval_project "x")
  local rc=0
  ( cd "$proj" && bash talaka/skills/contradictions-resolving/run-evals.sh nope ) >/dev/null 2>&1 || rc=$?
  assert_eq 2 "$rc" "unknown case is a usage error"
}

test_run_evals_reports_a_broken_judge() {
  local proj; proj=$(_eval_project "x")
  printf -- '- **Judge command:** `false`\n- **Generator command:** `bash %s`\n' "$proj/gen.sh" > "$proj/.tlk/PROJECT.md"
  local rc=0
  ( cd "$proj" && bash talaka/skills/contradictions-resolving/run-evals.sh --no-cache verbose-logs ) >/dev/null 2>&1 || rc=$?
  assert_eq 3 "$rc" "a broken judge is exit 3, never a score"
}

# --- shipped content -----------------------------------------------------------

test_every_eval_has_requirements_and_input() {
  local f
  for f in "$SKILL"/evals/*.md; do
    [ "$(basename "$f")" = README.md ] && continue
    assert_file_contains "$f" "## Requirements" "$(basename "$f"): has requirements"
    assert_file_contains "$f" "## Reference output" "$(basename "$f"): has a reference output"
    assert_file_contains "$f" "<!-- tlk:input:begin -->" "$(basename "$f"): has an input block"
    assert_file_contains "$f" "<!-- tlk:input:end -->" "$(basename "$f"): closes its input block"
  done
}

test_every_reference_the_skill_names_ships() {
  local r
  for r in $(grep -oE 'reference/[a-z-]+\.md' "$SKILL/SKILL.md" | sort -u); do
    assert_file_exists "$SKILL/$r" "SKILL.md names $r"
  done
}

test_principles_reference_lists_all_forty() {
  local n
  n=$(grep -cE '^## [0-9]+\. ' "$SKILL/reference/principles.md")
  assert_eq 40 "$n" "principles.md has 40 numbered principles"
}

run_tests "$@"
