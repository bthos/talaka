#!/usr/bin/env bash
# Tests for the migration runner (kit_run_migrations in lib.sh) and for each
# migration under shared/lifecycle/migrations/. The runner is exercised through
# lib.sh directly: it needs no install, so these stay fast on Git Bash.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

# A project with the kit's lifecycle tools and migrations copied in. lib.sh
# derives PROJECT_ROOT as the kit's parent, so this keeps writes in the sandbox.
_proj() {
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/talaka/shared"
  cp -R "$KIT_ROOT/shared/lifecycle" "$proj/talaka/shared/"
  printf '%s' "$proj"
}
# _migrate PROJ [ENV…] — source lib.sh there and run the migrations.
_migrate() {
  local proj="$1"; shift
  ( cd "$proj" && env "$@" bash -c 'source talaka/shared/lifecycle/tools/lib.sh && kit_run_migrations' )
}
# _fake PROJ NAME BODY — a migration in a private directory the runner is pointed at.
_fake() {
  mkdir -p "$1/fake-migrations"
  printf '%s\n' "$3" > "$1/fake-migrations/$2.sh"
}

test_runs_in_name_order_and_records_each() {
  local proj; proj=$(_proj)
  _fake "$proj" 002-second 'echo two >> "$ARTEFACTS/order"'
  _fake "$proj" 001-first  'echo one >> "$ARTEFACTS/order"'
  _migrate "$proj" KIT_MIGRATIONS_DIR="$proj/fake-migrations" >/dev/null 2>&1 || fail "runner failed"
  assert_eq "one two" "$(tr '\n' ' ' < "$proj/.tlk/order" | sed 's/ $//')" "applied in name order"
  assert_file_contains "$proj/.tlk/.migrations" "001-first"
  assert_file_contains "$proj/.tlk/.migrations" "002-second"
}

test_applied_migration_never_runs_again() {
  local proj; proj=$(_proj)
  _fake "$proj" 001-count 'echo x >> "$ARTEFACTS/runs"'
  _migrate "$proj" KIT_MIGRATIONS_DIR="$proj/fake-migrations" >/dev/null 2>&1
  _migrate "$proj" KIT_MIGRATIONS_DIR="$proj/fake-migrations" >/dev/null 2>&1
  assert_eq "1" "$(wc -l < "$proj/.tlk/runs" | tr -d ' ')" "ran once across two inits"
}

test_failure_is_not_recorded_and_stops_later_ones() {
  local proj; proj=$(_proj)
  _fake "$proj" 001-breaks 'false; echo reached >> "$ARTEFACTS/after-false"'
  _fake "$proj" 002-later  'echo ran >> "$ARTEFACTS/later"'
  local out rc=0; out=$(_migrate "$proj" KIT_MIGRATIONS_DIR="$proj/fake-migrations" 2>&1) || rc=$?
  assert_ne "0" "$rc" "runner reports the failure"
  assert_contains "$out" "001-breaks failed"
  assert_file_absent "$proj/.tlk/after-false" "set -e stopped the migration at its first failing command"
  assert_file_absent "$proj/.tlk/later" "a later migration never sees a half-migrated tree"
  [ ! -f "$proj/.tlk/.migrations" ] || assert_file_not_contains "$proj/.tlk/.migrations" "001-breaks" \
    "a failed migration is not recorded"
}

test_migration_cannot_leak_into_the_caller() {
  # Sourced in a subshell: an `exit` or a stray variable stays inside it.
  local proj; proj=$(_proj)
  _fake "$proj" 001-exits 'LEAK=1; exit 0'
  local out; out=$( cd "$proj" && KIT_MIGRATIONS_DIR="$proj/fake-migrations" bash -c \
    'source talaka/shared/lifecycle/tools/lib.sh && kit_run_migrations && echo "after:${LEAK:-unset}"' 2>&1 )
  assert_contains "$out" "after:unset"
}

test_archive_features_moves_the_flat_layout() {
  local proj; proj=$(_proj)
  local a="$proj/.tlk/archive"
  mkdir -p "$a/2026-08-10-login" "$a/2026-08-20-search" "$a/debug/2026-08-15-flaky" "$a/notes"
  printf 'x\n' > "$a/2026-08-10-login/LESSONS.md"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_exists "$a/features/2026-08-10-login/LESSONS.md" "contents moved with the folder"
  assert_dir_exists "$a/features/2026-08-20-search"
  assert_file_absent "$a/2026-08-10-login" "nothing left at the old path"
  assert_dir_exists "$a/debug/2026-08-15-flaky" "other kinds untouched"
  assert_dir_exists "$a/notes" "non-feature folders untouched"
  assert_contains "$out" "moved 2 archived feature(s)"
  assert_file_contains "$proj/.tlk/.migrations" "001-archive-features"
}

test_archive_features_leaves_a_name_clash_in_place() {
  local proj; proj=$(_proj)
  local a="$proj/.tlk/archive"
  mkdir -p "$a/2026-08-10-login" "$a/features/2026-08-10-login"
  printf 'old\n' > "$a/2026-08-10-login/spec.md"
  printf 'new\n' > "$a/features/2026-08-10-login/spec.md"
  local out; out=$(_migrate "$proj" 2>&1)
  assert_contains "$out" "already exists"
  assert_file_contains "$a/2026-08-10-login/spec.md" "old" "the clashing folder stays where it was"
  assert_file_contains "$a/features/2026-08-10-login/spec.md" "new" "the canonical copy is not overwritten"
}

test_archive_features_on_a_fresh_install_is_a_no_op() {
  local proj; proj=$(_proj)
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed on an empty tree: $out"
  assert_file_absent "$proj/.tlk/archive" "no archive created where there was none"
  assert_file_contains "$proj/.tlk/.migrations" "001-archive-features" "recorded, so it never runs again"
}

test_root_state_moves_into_artefacts() {
  local proj; proj=$(_proj)
  printf 'TEMPLATE_SHA=abc\n' > "$proj/.talaka.cfg"
  printf '.claude/agents/cmok.md\tdeadbeef\n' > "$proj/.talaka.files"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_contains "$proj/.tlk/.talaka.cfg" "TEMPLATE_SHA=abc" "cfg moved"
  assert_file_contains "$proj/.tlk/.talaka.files" "deadbeef" "manifest moved"
  assert_file_absent "$proj/.talaka.cfg"
  assert_file_absent "$proj/.talaka.files"
  assert_file_contains "$proj/.tlk/.migrations" "000-root-state-into-artefacts"
}

test_root_state_never_overwrites() {
  local proj; proj=$(_proj)
  mkdir -p "$proj/.tlk"
  printf 'old\n' > "$proj/.talaka.cfg"
  printf 'new\n' > "$proj/.tlk/.talaka.cfg"
  local out; out=$(_migrate "$proj" 2>&1)
  assert_contains "$out" "already exists"
  assert_file_contains "$proj/.tlk/.talaka.cfg" "new" "the artefacts copy is kept"
  assert_file_contains "$proj/.talaka.cfg" "old" "the root copy is left for a person"
}

test_teardown_migrates_but_not_on_dry_run() {
  local proj; proj=$(_proj)
  printf 'TEMPLATE_SHA=abc\n' > "$proj/.talaka.cfg"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/teardown.sh --yes --dry-run ) >/dev/null 2>&1 \
    || fail "teardown --dry-run failed"
  assert_file_exists "$proj/.talaka.cfg" "a dry run changes nothing"
  assert_file_absent "$proj/.tlk/.migrations" "a dry run records nothing"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/teardown.sh --yes ) >/dev/null 2>&1 \
    || fail "teardown failed"
  assert_file_absent "$proj/.talaka.cfg" "teardown ran the migrations first"
}

test_update_runs_the_migrations_before_init() {
  local proj; proj=$(_proj)
  mkdir -p "$proj/.tlk/archive/2026-08-10-login"
  # --help exits before anything is touched; the run itself is cut short by a
  # stub init.sh so only update.sh's own migration call is exercised.
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --help ) >/dev/null 2>&1
  assert_dir_exists "$proj/.tlk/archive/2026-08-10-login" "--help changes nothing"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$proj/talaka/shared/lifecycle/tools/init.sh"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/update.sh --no-pull ) >/dev/null 2>&1
  assert_dir_exists "$proj/.tlk/archive/features/2026-08-10-login" "update.sh migrated before init"
}

test_init_runs_the_migrations() {
  local proj; proj=$(make_tmp_project)
  install_kit_into "$proj"
  find "$proj/talaka/agents" -maxdepth 1 -name '*.md' ! -name 'cmok.md' -delete 2>/dev/null || true
  find "$proj/talaka/skills" -mindepth 1 -maxdepth 1 -type d ! -name 'requirements-eliciting' -exec rm -rf {} + 2>/dev/null || true
  mkdir -p "$proj/.tlk/archive/2026-08-10-login"
  ( cd "$proj" && bash talaka/shared/lifecycle/tools/init.sh --non-interactive ) >/dev/null 2>&1 || fail "init.sh failed"
  assert_dir_exists "$proj/.tlk/archive/features/2026-08-10-login" "init.sh migrated the archive"
}

test_migration_files_are_named_and_documented() {
  local f base
  for f in "$KIT_ROOT"/shared/lifecycle/migrations/*; do
    base="${f##*/}"
    [[ $base =~ ^[0-9]{3}-[a-z0-9-]+\.sh$ ]] || fail "$base: name must be NNN-<slug>.sh"
    grep -q "^# ${base:0:3} — " "$f" || fail "$base: header must start with '# ${base:0:3} — <what changes>'"
  done
}

# --- 002 — user prices ------------------------------------------------------
# _proj_prices PROJ — the kit's seed beside the lifecycle tools, and an install.
_proj_prices() {
  local proj; proj=$(_proj)
  mkdir -p "$proj/talaka/templates/autoresearch/tools" "$proj/.tlk/autoresearch/tools"
  cp "$KIT_ROOT/templates/autoresearch/tools/pricing.json" "$proj/talaka/templates/autoresearch/tools/"
  printf '%s' "$proj"
}

test_user_prices_untouched_install_is_a_no_op() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq not installed"; return; }
  local proj; proj=$(_proj_prices)
  cp "$KIT_ROOT/templates/autoresearch/tools/pricing.json" "$proj/.tlk/autoresearch/tools/"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_absent "$proj/.tlk/autoresearch/prices.json" "nothing to move"
  assert_file_contains "$proj/.tlk/.migrations" "002-user-prices"
}

test_user_prices_moves_edits_out_of_the_kit_table() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq not installed"; return; }
  local proj; proj=$(_proj_prices)
  local t="$proj/.tlk/autoresearch/tools/pricing.json"
  jq '.providers = {"bedrock": {"models": {"claude-opus-5": {"input": 9, "output": 9}}}}
      | .models["gpt-5"] = {"input": 1.25, "output": 10}
      | .models["claude-opus-5"].input = 4.5
      | del(.models["claude-fable-5"])' \
    "$KIT_ROOT/templates/autoresearch/tools/pricing.json" > "$t"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  local u="$proj/.tlk/autoresearch/prices.json"
  assert_file_exists "$u"
  assert_eq "9" "$(jq '.providers.bedrock.models["claude-opus-5"].input' "$u")" "providers moved"
  assert_eq "1.25" "$(jq '.models["gpt-5"].input' "$u")" "a model the kit does not sell moved"
  assert_eq "4.5" "$(jq '.models["claude-opus-5"].input' "$u")" "a hand-changed list price moved"
  assert_eq "null" "$(jq '.models["claude-sonnet-5"]' "$u")" "an unchanged seed price stays the kit's"
  assert_eq "null" "$(jq '.models["claude-fable-5"]' "$u")" "a removed model is not a user price"
  assert_file_exists "$t" "the kit's copy is left for update.sh"
  assert_contains "$out" "moved 3 price entries"
}

test_user_prices_fetched_prices_stay_the_kits() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq not installed"; return; }
  local proj; proj=$(_proj_prices)
  jq '._fetched = "2026-12-10T00:00:00Z" | .models["claude-opus-5"].input = 4.5' \
    "$KIT_ROOT/templates/autoresearch/tools/pricing.json" > "$proj/.tlk/autoresearch/tools/pricing.json"
  _migrate "$proj" >/dev/null 2>&1 || fail "migrations failed"
  assert_file_absent "$proj/.tlk/autoresearch/prices.json" "a fetched price is not the user's"
}

test_user_prices_stray_table_is_moved_and_retired() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq not installed"; return; }
  local proj; proj=$(_proj_prices)
  printf '{"models": {"local-llama": {"input": 0, "output": 0}}, "default_model": "local-llama"}\n' \
    > "$proj/.tlk/autoresearch/pricing.json"
  _migrate "$proj" >/dev/null 2>&1 || fail "migrations failed"
  local u="$proj/.tlk/autoresearch/prices.json"
  assert_eq "0" "$(jq '.models["local-llama"].output' "$u")"
  assert_eq '"local-llama"' "$(jq '.default_model' "$u")"
  assert_file_absent "$proj/.tlk/autoresearch/pricing.json" "the stray path is no longer read"
  assert_file_exists "$proj/.tlk/autoresearch/pricing.json.bak"
}

test_user_prices_never_overwrites() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq not installed"; return; }
  local proj; proj=$(_proj_prices)
  printf '{"models": {"mine": {"input": 1, "output": 1}}}\n' > "$proj/.tlk/autoresearch/prices.json"
  printf '{"models": {"stray": {"input": 2, "output": 2}}}\n' > "$proj/.tlk/autoresearch/pricing.json"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_contains "$out" "prices.json already exists"
  assert_eq "null" "$(jq '.models.stray' "$proj/.tlk/autoresearch/prices.json")" "prices.json untouched"
  assert_file_exists "$proj/.tlk/autoresearch/pricing.json" "both copies left"
}

# --- 003 — price tools renamed ---------------------------------------------
_blob_of() { tr -d '\r' < "$1" | git hash-object --stdin; }

test_price_tools_untouched_old_copies_are_removed() {
  local proj; proj=$(_proj); local t="$proj/.tlk/autoresearch/tools"
  mkdir -p "$t"
  echo 'old kit copy' > "$t/prices.sh"; echo 'old kit lib' > "$t/prices.jq"; echo 'mine' > "$t/estimate.sh"
  printf '%s prices.sh\n%s prices.jq\n%s estimate.sh\n' "$(_blob_of "$t/prices.sh")" "$(_blob_of "$t/prices.jq")" "$(_blob_of "$t/estimate.sh")" > "$t/.kit-blobs"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_absent "$t/prices.sh" "an untouched copy goes"
  assert_file_absent "$t/prices.jq"
  assert_file_not_contains "$t/.kit-blobs" "prices.sh" "and its install record"
  assert_file_contains "$t/.kit-blobs" "estimate.sh" "other records stay"
  assert_contains "$out" "now price.sh"
}

test_price_tools_edited_old_copy_is_kept() {
  local proj; proj=$(_proj); local t="$proj/.tlk/autoresearch/tools"
  mkdir -p "$t"; echo 'kit copy' > "$t/prices.sh"
  printf '%s prices.sh\n' "$(_blob_of "$t/prices.sh")" > "$t/.kit-blobs"
  echo '# my edit' >> "$t/prices.sh"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_contains "$t/prices.sh" "# my edit" "your edits are not deleted"
  assert_contains "$out" "has your edits and is kept"
}

test_price_tools_no_autoresearch_is_a_no_op() {
  local proj; proj=$(_proj)
  local out; out=$(_migrate "$proj" 2>&1) || fail "migrations failed: $out"
  assert_file_contains "$proj/.tlk/.migrations" "003-price-tool-names"
}

test_research_folder_moves_research_only_folders() {
  local proj; proj=$(_proj)
  mkdir -p "$proj/talaka/shared/project/tools"
  cp "$KIT_ROOT/shared/project/tools/archive-move.sh" "$proj/talaka/shared/project/tools/"
  local f="$proj/.tlk/features" d
  for d in 2026-10-01-research-pager 2026-10-02-research-grown 2026-10-03-research-built \
           2026-10-04-research-taken 2026-10-05-billing; do
    mkdir -p "$f/$d"; echo "brief" > "$f/$d/research-brief.md"
  done
  printf '## 2026-10-01 10:00 research-briefing → Coordinator [research] done\nResult: x\n' > "$f/2026-10-01-research-pager/handoff-log.md"
  echo '{}' > "$f/2026-10-01-research-pager/metrics.jsonl"
  echo "spec" > "$f/2026-10-02-research-grown/spec.md"
  printf '## 2026-10-03 10:00 cmok → Coordinator [build] done\n' > "$f/2026-10-03-research-built/handoff-log.md"
  mkdir -p "$proj/.tlk/research/2026-10-04-research-taken"
  local out; out=$(_migrate "$proj" 2>&1) || fail "migration failed: $out"
  assert_file_exists "$proj/.tlk/research/2026-10-01-research-pager/metrics.jsonl" "research-only folder moved whole"
  if [ -e "$f/2026-10-01-research-pager" ]; then fail "the old folder is still there"; fi
  assert_file_exists "$f/2026-10-02-research-grown/spec.md" "a folder with a spec stays a feature"
  assert_file_exists "$f/2026-10-03-research-built/research-brief.md" "a folder another worker returned from stays"
  assert_file_exists "$f/2026-10-04-research-taken/research-brief.md" "a name clash is left in place"
  assert_contains "$out" "research/2026-10-04-research-taken already exists" "the clash is reported"
  assert_file_exists "$f/2026-10-05-billing/research-brief.md" "a feature with a brief stays"
}

test_research_folder_on_a_fresh_install_is_a_no_op() {
  local proj; proj=$(_proj)
  _migrate "$proj" >/dev/null 2>&1 || fail "migration failed"
  if [ -e "$proj/.tlk/research" ]; then fail "created research/ out of nothing"; fi
}

run_tests "$@"
